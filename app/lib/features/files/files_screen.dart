import 'dart:async';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import 'package:paranoic/core/core.dart';
import 'package:paranoic/core/live_core.dart';
import 'package:paranoic/services/app_start.dart' show requestStorageAccess;
import 'package:paranoic/design/controls.dart';
import 'package:paranoic/design/file_badge.dart';
import 'package:paranoic/design/glass2.dart';
import 'package:paranoic/design/icons.dart';
import 'package:paranoic/design/notice.dart' show notifyError;
import 'package:paranoic/design/prefs.dart';
import 'package:paranoic/design/pressable.dart';
import 'package:paranoic/design/theme.dart';
import 'package:paranoic/features/files/drive_actions.dart' show showRemovableDriveSheet;
import 'package:paranoic/features/files/file_actions.dart';
import 'package:paranoic/features/files/folder_picker.dart' show pickFolder;
import 'package:paranoic/features/protection/android_vaults.dart';
import 'package:paranoic/features/tools/doc_metadata.dart' show isMetadataDocument, showDocumentMetadataSheet;
import 'package:paranoic/features/tools/live_archives.dart' show extractArchiveInPlace;
import 'package:paranoic/features/tools/live_servers.dart' show connectSavedServer;
import 'package:paranoic/features/tools/tools.dart';
import 'package:paranoic/features/viewers/live_viewers.dart' show photoExtensions;
import 'package:paranoic/features/viewers/open_file.dart';
import 'package:paranoic/services/core_services.dart' show NoSpaceError, SavedServerInfo;
import 'package:paranoic/services/local_image.dart';
import 'package:paranoic/services/thumb_queue.dart';
import 'package:paranoic/platform/device.dart';
import 'package:paranoic/platform/vaults.dart';
import 'package:paranoic/design/l10n.dart';

part 'files_widgets.dart';

const _ok = Color(0xFF8FE3A6);

enum _View { list, grid }

/// Files in the glass style: the place, tabs, history and breadcrumbs, list or grid, selection and the per-file sheet.
/// From 700 dp it adds the reference Fold columns: places on the left, the preview on the right.
class FilesScreen extends StatefulWidget {
  const FilesScreen({super.key, required this.core, required this.onNotice, this.initialFolder, this.initialPlace, this.topInset = 0, this.bottomInset = 0});
  /// A folder path (parts joined by '/') of [initialPlace] (or the first place) to open with.
  final String? initialFolder, initialPlace;
  final LiveCore core;
  final void Function(String) onNotice;
  /// Free room above the first card, so the rounded edge of the page does not cut its rim; it scrolls away.
  final double topInset;
  final double bottomInset;

  @override
  State<FilesScreen> createState() => FilesScreenState();
}

class FilesScreenState extends State<FilesScreen> {
  late bool _inHub = widget.initialFolder == null && widget.initialPlace == null;
  String? _lastPlaceBeforeHub;
  /// The id of the place open now ([initialPlace] may be an id or a title saved by an older version).
  late String place = widget.core.resolvePlace(widget.initialPlace ?? '') ?? widget.core.places.firstOrNull?.id ?? '';
  String get placeTitle => widget.core.placeTitleById(place) ?? '';
  late final path = <String>[...?widget.initialFolder?.split('/').where((p) => p.isNotEmpty)];
  final forward = <String>[];
  var view = Prefs.get<String>('files.view') == 'grid' ? _View.grid : _View.list;
  /// Open tabs: place, folder path and whether the tab is pinned. The live place and path belong to [tab].
  late final tabs = <(String, List<String>, bool)>[(place, [...path], false)];
  int tab = 0;
  /// Wide screens: a second file pane instead of the preview, for copying and moving.
  bool dual = false;

  void _syncSelecting() {
    final active = !_inHub && selected.isNotEmpty;
    if (widget.core.filesSelecting.value != active) {
      widget.core.filesSelecting.value = active;
    }
  }

  void _clearSelection() {
    selected.clear();
    _syncSelecting();
  }

  void _save() => tabs[tab] = (place, [...path], tabs[tab].$3);

  void _enterPlace(String p) => setState(() {
        place = p;
        path.clear();
        forward.clear();
        selected.clear();
        focused = null;
        _inHub = false;
        _syncSelecting();
      });

  void _enterFolder(String folder) {
    final internal = widget.core.places.where((p) => widget.core.isInternalMemory(p.id)).firstOrNull;
    if (internal == null) {
      widget.onNotice(t.filesSafGrantStorageHint);
      return;
    }
    setState(() {
      place = internal.id;
      path..clear()..add(folder);
      forward.clear();
      selected.clear();
      focused = null;
      _inHub = false;
      _syncSelecting();
    });
  }

  void _leaveToHub() => setState(() {
        _lastPlaceBeforeHub = place;
        _inHub = true;
        selected.clear();
        _searching = false;
        _searchCtrl.clear();
        _syncSelecting();
      });

  /// Right-to-left swipe back handler called from GlassShell.
  /// Returns true if an internal step back was consumed; false when already at Files Hub.
  bool handleSwipeBack() {
    if (path.isNotEmpty) {
      back();
      return true;
    }
    if (!_inHub) {
      _leaveToHub();
      return true;
    }
    return false;
  }

  /// Left-to-right swipe forward handler called from GlassShell.
  bool handleSwipeForward() {
    if (_inHub && _lastPlaceBeforeHub != null) {
      setState(() {
        place = _lastPlaceBeforeHub!;
        _inHub = false;
        _syncSelecting();
      });
      return true;
    }
    if (!_inHub && forward.isNotEmpty) {
      ahead();
      return true;
    }
    return false;
  }

  void switchTab(int i) => setState(() {
        _save();
        tab = i;
        place = tabs[i].$1;
        path..clear()..addAll(tabs[i].$2);
        forward.clear();
        _clearSelection();
      });

  void addTab() => setState(() {
        _save();
        tabs.add((place, <String>[], false));
        tab = tabs.length - 1;
        path.clear();
        forward.clear();
        _clearSelection();
      });

  void closeTab(int i) {
    if (tabs[i].$3) return widget.onNotice(t.filesUnpinTabFirst);
    if (tabs.length == 1) return;
    setState(() {
      _save();
      tabs.removeAt(i);
      tab = tab >= i && tab > 0 ? tab - 1 : tab;
      place = tabs[tab].$1;
      path..clear()..addAll(tabs[tab].$2);
      _clearSelection();
    });
  }

  void pinTab(int i) => setState(() {
        _save();
        final tabEntry = tabs.removeAt(i);
        final pinned = !tabEntry.$3;
        final current = tab == i;
        final at = pinned ? tabs.where((x) => x.$3).length : tabs.length;
        tabs.insert(at, (tabEntry.$1, tabEntry.$2, pinned));
        if (current) tab = at;
        widget.onNotice(pinned ? t.filesTabPinned : t.filesTabUnpinned);
      });
  final selected = <String>{};
  String? focused;
  bool _searching = false;
  final _searchCtrl = TextEditingController();

  @override
  void dispose() {
    if (widget.core.filesSelecting.value) {
      WidgetsBinding.instance.addPostFrameCallback((_) => widget.core.filesSelecting.value = false);
    }
    _searchCtrl.dispose();
    super.dispose();
  }

  List<FileEntry>? _lastRaw;
  String? _lastEntriesKey;
  List<FileEntry> _cachedEntries = const [];

  List<FileEntry> get entries {
    final all = widget.core.entries(place, path.join('/'));
    final q = _searching ? _searchCtrl.text.trim().toLowerCase() : '';
    final sort = Prefs.get<String>('files.sort');
    final foldersFirst = Prefs.get<bool>('files.foldersFirst');
    final key = '$q\u0000$sort\u0000$foldersFirst';
    if (identical(_lastRaw, all) && _lastEntriesKey == key) return _cachedEntries;
    _lastRaw = all;
    _lastEntriesKey = key;

    bool keep(FileEntry e) => q.isEmpty || e.name.toLowerCase().contains(q);
    int by(FileEntry a, FileEntry b) {
      if (foldersFirst && a.folder != b.folder) return a.folder ? -1 : 1;
      return switch (sort) {
        'size' => (b.bytes ?? 0).compareTo(a.bytes ?? 0),
        'type' => a.extension.compareTo(b.extension),
        'date' => b.modifiedMs != null && a.modifiedMs != null ? b.modifiedMs!.compareTo(a.modifiedMs!) : b.id.compareTo(a.id),
        _ => a.name.toLowerCase().compareTo(b.name.toLowerCase()),
      };
    }
    final list = all.where(keep).toList()..sort(by);
    return _cachedEntries = list;
  }

  void openFolder(String name) => setState(() { path.add(name); forward.clear(); _clearSelection(); focused = null; });
  void back() {
    if (path.isNotEmpty) {
      setState(() { forward.add(path.removeLast()); _clearSelection(); focused = null; });
    } else if (!_inHub) {
      _leaveToHub();
    }
  }
  void ahead() { if (forward.isNotEmpty) setState(() { path.add(forward.removeLast()); _clearSelection(); }); }

  void open(FileEntry e, List<FileEntry> list) {
    if (e.folder) return openFolder(e.name);
    openFile(context, e, widget.onNotice, siblings: list, core: widget.core);
  }

  void act(FileAction action, List<FileEntry> items) =>
      fileAction(
        context,
        action,
        [for (final e in items) e.name],
        widget.core,
        widget.onNotice,
        entries: items,
        onCompleted: () {
          if (mounted && selected.isNotEmpty) setState(_clearSelection);
        },
      );

  void toggle(FileEntry e) => setState(() {
        if (!selected.remove(e.id)) selected.add(e.id);
        _syncSelecting();
      });

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Listenable.merge([widget.core.changes, Prefs.values]),
        builder: (context, _) => _build(context),
      );

  Widget _build(BuildContext context) => LayoutBuilder(builder: (context, box) {
        // The real core loads places after start: fall back to the first place while the chosen one is missing.
        if (widget.core.places.isNotEmpty && !widget.core.places.any((p) => p.id == place)) place = widget.core.places.first.id;
        final live = widget.core;
        live.openPlace = place; live.openPath = path.join('/');
        final fold = box.maxWidth >= 700;
        if (!fold && _inHub) return _hub(context);
        final list = entries;
        if (selected.isNotEmpty && !live.isListingLoading(place, path.join('/'))) {
          final visible = {for (final e in list) e.id};
          final had = selected.length;
          selected.retainAll(visible);
          if (selected.length != had && selected.isEmpty && live.filesSelecting.value) {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (mounted) _syncSelecting();
            });
          }
        }
        final main = _main(list, fold, box.maxWidth);
        if (!fold) return main;
        final focus = list.where((e) => e.id == focused).firstOrNull ?? list.where((e) => !e.folder).firstOrNull;
        return Padding(padding: EdgeInsets.only(top: widget.topInset), child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          SizedBox(width: box.maxWidth >= 1000 ? 220 : 190, child: SingleChildScrollView(
            padding: EdgeInsets.only(bottom: widget.bottomInset),
            child: _Places(
                current: place,
                places: widget.core.places,
                disconnectedServers: widget.core.disconnectedServers,
                cloudSubtitle: _cloudSubtitle(),
                onPick: (p) => setState(() { place = p; path.clear(); forward.clear(); _clearSelection(); }),
                onConnectServer: _connectAndOpenServer,
                onNotice: widget.onNotice,
                onTool: tool,
                onAttach: _attach,
                onFolder: (f) => setState(() {
                  place = widget.core.places.first.id; path..clear()..add(f); forward.clear(); _clearSelection();
                })),
          )),
          const SizedBox(width: 12),
          Expanded(child: main),
          if (box.maxWidth >= 860 && dual) ...[
            const SizedBox(width: 12),
            SizedBox(width: box.maxWidth >= 1000 ? 340 : 280, child: SingleChildScrollView(
              padding: EdgeInsets.only(bottom: widget.bottomInset),
              child: _SecondPane(core: widget.core, from: place, picked: [
                for (final e in list) if (selected.contains(e.id)) e], onNotice: widget.onNotice, onDone: () => setState(_clearSelection)),
            )),
          ] else if (box.maxWidth >= 860 && focus != null) ...[
            const SizedBox(width: 12),
            SizedBox(width: box.maxWidth >= 1000 ? 300 : 260, child: SingleChildScrollView(
              padding: EdgeInsets.only(bottom: widget.bottomInset),
              child: _Preview(entry: focus, where: placeTitle, onOpen: () => open(focus, list),
                  onAction: (a) => a == FileAction.more ? _sheet(focus, list) : act(a, [focus])),
            )),
          ],
        ]));
      });

  Widget _hub(BuildContext context) {
    final live = widget.core;
    final trashCount = live.trashCount;

    final tools = <(String icon, Color tint, String title, String sub, VoidCallback onTap)>[
      ('documentCat', Palette.blue, t.categoryDocuments, t.filesAllDocuments, () => tool('documents')),
      ('downloadCat', Palette.text, t.categoryDownloads, t.filesDownloadsSubtitle, () => _enterFolder('Download')),
      (
        'trash',
        const Color(0xFFE7A5A5),
        t.trashTitle,
        trashCount > 0 ? t.commonObjectsCount(trashCount) : t.commonEmpty,
        () => tool('trash'),
      ),
      ('scan', Palette.green, t.toolScannerTitle, t.toolScannerSubtitle, () => tool('scanner')),
      ('qr', Palette.blue, t.toolTransferTitle, t.toolTransferSubtitle, () => tool('transfer')),
      ('upload', Palette.sand, t.backupTitle, t.backupSub, () => tool('backup')),
    ];

    return SingleChildScrollView(
      padding: EdgeInsets.only(top: widget.topInset, bottom: widget.bottomInset + 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ValueListenableBuilder(
              valueListenable: live.storageNeeded,
              builder: (context, needed, _) => needed ? _safAccessCard() : const SizedBox.shrink(),
            ),

          // Top bar: search
          Row(children: [
            Expanded(
              child: Pressable(
                onTap: () => tool('search'),
                child: Glass2(
                  depth: 1,
                  radius: 16,
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
                  child: Row(children: [
                    RefIcon('search', size: 17, color: Palette.faint),
                    const SizedBox(width: 9),
                    Expanded(
                      child: Text(
                        t.filesSearchHint,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: ts(13, color: Palette.faint),
                      ),
                    ),
                  ]),
                ),
              ),
            ),
          ]),
          const SizedBox(height: 14),

          // МЕСТА ХРАНЕНИЯ
          Padding(
            padding: const EdgeInsets.only(left: 4, bottom: 7),
            child: Text(
              t.filesPlacesSection,
              style: ts(10.5, weight: FontWeight.w600, color: Palette.faint).copyWith(letterSpacing: 0.7),
            ),
          ),
          Glass2(
            depth: 1,
            radius: 21,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
            child: _HubHairlineList(children: [
              for (final p in widget.core.places)
                _HubPlaceRow(
                  icon: p.icon,
                  tint: p.icon == 'cloud' ? Palette.green : (widget.core.isRemovableVolume(p.id) ? Palette.sand : Palette.blue),
                  title: p.title,
                  subtitle: p.value != null ? t.filesUsedSpace(p.value!) : (p.detail ?? t.filesDeviceFolders),
                  onTap: () => _enterPlace(p.id),
                  onMenu: widget.core.isRemovableVolume(p.id)
                      ? () => unawaited(showRemovableDriveSheet(context, widget.core, p.id, p.title, widget.onNotice))
                      : widget.core.isConnectedFolder(p.id)
                          ? () => unawaited(_showConnectedFolderSheet(p.id, p.title))
                          : null,
                ),
              for (final s in widget.core.disconnectedServers)
                _HubPlaceRow(
                  icon: 'cloud',
                  tint: Palette.faint,
                  title: s.label,
                  subtitle: s.rememberPassword ? t.cloudTapToConnect : t.cloudAskPasswordSub,
                  onTap: () => unawaited(_connectAndOpenServer(s)),
                ),
              _HubPlaceRow(
                icon: 'plus',
                tint: Palette.green,
                title: t.filesConnectFolder,
                subtitle: t.filesConnectFolderSubtitle,
                onTap: _attach,
              ),
              _HubPlaceRow(
                icon: 'server',
                tint: Palette.accent,
                title: t.cloudTitle,
                subtitle: _cloudSubtitle(),
                onTap: () => tool('servers'),
              ),
            ]),
          ),
          const SizedBox(height: 14),

          // РАБОТА С ФАЙЛАМИ (2-col grid)
          Padding(
            padding: const EdgeInsets.only(left: 4, bottom: 8),
            child: Text(
              t.filesToolsSection,
              style: ts(10.5, weight: FontWeight.w600, color: Palette.faint).copyWith(letterSpacing: 0.7),
            ),
          ),
          for (var i = 0; i < tools.length; i += 2)
            Padding(
              padding: EdgeInsets.only(bottom: i + 2 < tools.length ? 10 : 0),
              child: Row(children: [
                Expanded(
                  child: _HubToolTile(
                    icon: tools[i].$1,
                    tint: tools[i].$2,
                    title: tools[i].$3,
                    subtitle: tools[i].$4,
                    onTap: tools[i].$5,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: i + 1 < tools.length
                      ? _HubToolTile(
                          icon: tools[i + 1].$1,
                          tint: tools[i + 1].$2,
                          title: tools[i + 1].$3,
                          subtitle: tools[i + 1].$4,
                          onTap: tools[i + 1].$5,
                        )
                      : const SizedBox.shrink(),
                ),
              ]),
            ),
        ],
      ),
    );
  }

  Widget _safAccessCard() => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Glass2(
          depth: 1,
          radius: 20,
          padding: const EdgeInsets.all(14),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              RefIcon('folder', size: 17, color: Palette.sand),
              const SizedBox(width: 8),
              Expanded(child: Text(t.safModeTitle, style: ts(14.5, weight: FontWeight.w600))),
            ]),
            const SizedBox(height: 6),
            Text(t.safModeBody, style: ts(12, color: Palette.faint)),
            const SizedBox(height: 10),
            AccentButton(label: t.safConnectAction, icon: 'plus', onTap: _attach),
            const SizedBox(height: 8),
            GhostButton(label: t.safFullAccessAction, icon: 'permissions', onTap: requestStorageAccess),
          ]),
        ),
      );

  Widget _main(List<FileEntry> list, bool fold, double width) {
    final scroll = CustomScrollView(
          scrollCacheExtent: const ScrollCacheExtent.pixels(320),
          slivers: [
            if (!fold && selected.isEmpty) SliverToBoxAdapter(child: SizedBox(height: widget.topInset)),
            SliverToBoxAdapter(
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                if (widget.core case LiveCore live)
                  ValueListenableBuilder(
                    valueListenable: live.storageNeeded,
                    builder: (context, needed, _) => needed ? _safAccessCard() : const SizedBox.shrink(),
                  ),
                if (widget.core case LiveCore live)
                  if (LiveCore.vaultFormat(widget.core.entries(place, path.join('/'))) case final cryptomator?)
                    if (Vaults().available)
                      Padding(padding: const EdgeInsets.only(bottom: 10), child: Glass2(depth: 1, radius: 20, padding: const EdgeInsets.all(14),
                          child: Row(children: [
                            IconDisc('vaultfolder', color: Palette.green, size: 38),
                            const SizedBox(width: 10),
                            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                              Text(t.vaultFolderTitle, style: ts(14.5, weight: FontWeight.w600)),
                              Text(cryptomator ? 'Cryptomator' : 'Paranoic', style: ts(12, color: Palette.faint)),
                            ])),
                            AccentButton(label: t.fileOpen, icon: 'lock', onTap: () {
                              final (placeId, at) = live.here;
                              openAndroidVault(context, widget.onNotice, name: path.isEmpty ? placeTitle : path.last,
                                  placeId: placeId, path: at, cryptomator: cryptomator);
                            }),
                          ]))),
                if (!fold) ...[
                  Row(children: [
                    Pressable(
                      onTap: _leaveToHub,
                      child: Glass2(
                        depth: 1,
                        radius: 14,
                        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
                        child: Row(mainAxisSize: MainAxisSize.min, children: [
                          RefIcon('back', size: 15, color: Palette.text),
                          const SizedBox(width: 5),
                          Text(t.filesPlacesTitle, style: ts(12.5, weight: FontWeight.w600)),
                        ]),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Pressable(
                        onTap: _pickPlace,
                        child: Glass2(
                          depth: 1,
                          radius: 14,
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                          child: Row(children: [
                            const StatusDot(_ok, size: 6),
                            const SizedBox(width: 8),
                            Expanded(child: Text(placeTitle, maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(13, weight: FontWeight.w600))),
                            RefIcon('chev', size: 15, color: Palette.faint),
                          ]),
                        ),
                      ),
                    ),
                  ]),
                  const SizedBox(height: 10),
                ],
                // A phone has no room for tabs; those opened on a wide screen stay reachable.
                if (fold || tabs.length > 1) ...[
                _Tabs(tabs: [for (var i = 0; i < tabs.length; i++) (i == tab ? (path.isEmpty ? placeTitle : path.last)
                    : (tabs[i].$2.isEmpty ? (widget.core.placeTitleById(tabs[i].$1) ?? t.spaceDevice) : tabs[i].$2.last), tabs[i].$3)],
                    current: tab, onSelect: switchTab, onClose: closeTab, onPin: pinTab, onAdd: addTab),
                const SizedBox(height: 10),
                ],
                Row(children: [
                  _Round(icon: 'back', enabled: path.isNotEmpty || !fold, onTap: back),
                  if (fold) ...[
                    const SizedBox(width: 6),
                    _Round(icon: 'next', enabled: forward.isNotEmpty, onTap: ahead),
                  ],
                  const SizedBox(width: 10),
                  Expanded(child: _Crumbs(place: widget.core.isInternalMemory(place) ? t.placeInternalShort : placeTitle, path: path, onGo: (i) => setState(() { path.removeRange(i, path.length); _clearSelection(); }))),
                  _Round(icon: 'search', active: _searching, onTap: () => setState(() {
                    _searching = !_searching;
                    if (!_searching) _searchCtrl.clear();
                  })),
                  const SizedBox(width: 6),
                  _Segment(view: view, onChange: (v) => setState(() => view = v)),
                  const SizedBox(width: 6),
                  _Round(icon: 'more', onTap: () => _folderMenu(list, fold)),
                  if (width >= 860) ...[const SizedBox(width: 6), _Round(icon: 'copy', active: dual, onTap: () => setState(() => dual = !dual))],
                ]),
                AnimatedSize(
                  duration: const Duration(milliseconds: 180),
                  child: _searching
                      ? Padding(
                          padding: const EdgeInsets.only(top: 10),
                          child: Glass2(
                            depth: 1,
                            radius: 16,
                            padding: const EdgeInsets.only(left: 12, right: 6),
                            child: Row(children: [
                              RefIcon('search', size: 17, color: Palette.faint),
                              const SizedBox(width: 8),
                              Expanded(child: TextField(
                                controller: _searchCtrl,
                                autofocus: true,
                                onChanged: (_) => setState(() {}),
                                style: ts(14),
                                cursorColor: Palette.accent,
                                decoration: InputDecoration(
                                  border: InputBorder.none,
                                  isDense: true,
                                  contentPadding: const EdgeInsets.symmetric(vertical: 10),
                                  hintText: t.filesFilterInFolder,
                                  hintStyle: ts(13.5, color: Palette.faint),
                                ),
                              )),
                              if (_searchCtrl.text.isNotEmpty)
                                Pressable(onTap: () => setState(_searchCtrl.clear), child: Padding(padding: const EdgeInsets.all(6), child: RefIcon('x', size: 16, color: Palette.faint))),
                              Pressable(
                                onTap: () => tool('search'),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                                  child: Text(t.filesSearchEverywhere, style: ts(12, weight: FontWeight.w600, color: Palette.accent)),
                                ),
                              ),
                            ]),
                          ),
                        )
                      : const SizedBox.shrink(),
                ),
                const SizedBox(height: 8),
                if (place == widget.core.appPlaceId && path.isEmpty)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Glass2(
                      depth: 1,
                      radius: 16,
                      tint: Palette.sand.withValues(alpha: .10),
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                      child: Row(children: [
                        RefIcon('issue', size: 17, color: Palette.sand),
                        const SizedBox(width: 9),
                        Expanded(
                          child: Text(t.backupFilesBannerText, style: ts(11.5, color: Palette.text.withValues(alpha: .88))),
                        ),
                        const SizedBox(width: 8),
                        Pressable(
                          onTap: () => tool('backup'),
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(10),
                              color: Palette.sand.withValues(alpha: .20),
                              border: Border.all(color: Palette.sand.withValues(alpha: .42)),
                            ),
                            child: Text(t.backupFilesBannerAction, style: ts(11.5, weight: FontWeight.w700, color: Palette.sand)),
                          ),
                        ),
                      ]),
                    ),
                  ),
                Padding(padding: const EdgeInsets.only(left: 4, bottom: 8), child: Text(t.commonObjectsCount(list.length), style: ts(11.5, color: Palette.faint))),
              ]),
            ),
            if (view == _View.list)
              SliverList.builder(
                itemCount: list.length,
                itemBuilder: (context, index) {
                  final e = list[index];
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: RepaintBoundary(
                      child: _Row(
                        entry: e,
                        selected: selected.contains(e.id),
                        focused: fold && focused == e.id,
                        selecting: selected.isNotEmpty,
                        onTap: () => selected.isNotEmpty || (dual && !e.folder) ? toggle(e) : (fold && !e.folder ? setState(() => focused = e.id) : open(e, list)),
                        onDoubleTap: selected.isNotEmpty ? null : () => open(e, list),
                        onLongPress: () => toggle(e),
                        onMenu: selected.isNotEmpty ? null : () => _sheet(e, list),
                      ),
                    ),
                  );
                },
              )
            else
              SliverGrid.builder(
                gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: width >= 1000 ? 5 : width >= 700 ? 4 : 3,
                  mainAxisSpacing: 8,
                  crossAxisSpacing: 8,
                  childAspectRatio: .82,
                ),
                itemCount: list.length,
                itemBuilder: (context, index) {
                  final e = list[index];
                  return RepaintBoundary(
                    child: _Tile(
                      entry: e,
                      selected: selected.contains(e.id),
                      onTap: () => selected.isNotEmpty ? toggle(e) : open(e, list),
                      onLongPress: () => toggle(e),
                    ),
                  );
                },
              ),
            SliverToBoxAdapter(child: SizedBox(height: widget.bottomInset + 14)),
          ],
        );
    final allSelected = list.isNotEmpty && selected.length == list.length;
    final body = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (selected.isNotEmpty)
          Padding(
            padding: EdgeInsets.only(top: fold ? 0 : widget.topInset, bottom: 8),
            child: _SelectionBar(
              count: selected.length,
              allSelected: allSelected,
              onToggleAll: () => setState(() {
                if (allSelected) {
                  selected.clear();
                } else {
                  selected.addAll(list.map((e) => e.id));
                }
                _syncSelecting();
              }),
              onClear: () => setState(_clearSelection),
              onAction: (a) {
                final picked = [for (final e in list) if (selected.contains(e.id)) e];
                a == FileAction.more ? _selectionMenu(picked) : act(a, picked);
              },
            ),
          ),
        Expanded(child: scroll),
      ],
    );
    if (!fold) {
      return Padding(padding: const EdgeInsets.symmetric(horizontal: 4), child: body);
    }
    return Glass2(radius: 26, padding: const EdgeInsets.fromLTRB(14, 14, 14, 0), child: body);
  }

  /// What does not fit the selection bar.
  void _selectionMenu(List<FileEntry> picked) => showGlassSheet<void>(context, title: t.filesSelectedCount(picked.length),
      body: (sheet) => GlassList(children: [
            for (final action in [FileAction.rename, FileAction.archive, if (picked.any((e) => !e.folder)) FileAction.toVault, FileAction.favourite])
              GlassRow(icon: action.icon, title: action == FileAction.rename && picked.length > 1 ? t.batchRenameTitle : action.title,
                  tint: action == FileAction.toVault ? Palette.green : null, onTap: () {
                    Navigator.of(sheet).pop();
                    act(action, picked);
                  }),
          ]));

  String _cloudSubtitle() {
    final all = widget.core.savedServers;
    if (all.isEmpty) return t.filesCloudSubtitle;
    final connected = all.where((s) => s.connected).length;
    return connected > 0 ? t.cloudConnectedCount(connected) : t.cloudSavedCount(all.length);
  }

  Future<void> _connectAndOpenServer(SavedServerInfo server) async {
    final ok = await connectSavedServer(context, widget.core, server, widget.onNotice);
    if (!ok || !mounted) return;
    _enterPlace(server.id);
  }

  void _pickPlace() => showGlassSheet(
        context,
        title: t.filesPlaceTitle,
        body: (sheet) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            menuSection(t.filesStoragesHeader, [
              for (final p in widget.core.places)
                GlassRow(
                  icon: p.icon,
                  title: p.title,
                  subtitle: p.value ?? p.detail,
                  tint: p.id == place ? Palette.accent : null,
                  onTap: () {
                    Navigator.of(sheet).pop();
                    setState(() {
                      place = p.id;
                      path.clear();
                      forward.clear();
                      _clearSelection();
                    });
                  },
                ),
              GlassRow(
                icon: 'plus',
                title: t.filesConnectFolder,
                subtitle: t.filesFolderOnDevice,
                onTap: () {
                  Navigator.of(sheet).pop();
                  _attach();
                },
              ),
            ]),
            menuSection(t.cloudTitle, [
              for (final s in widget.core.disconnectedServers)
                GlassRow(
                  icon: 'cloud',
                  title: s.label,
                  subtitle: s.rememberPassword ? t.cloudTapToConnect : t.cloudAskPasswordSub,
                  onTap: () {
                    Navigator.of(sheet).pop();
                    unawaited(_connectAndOpenServer(s));
                  },
                ),
              GlassRow(
                icon: 'cloud',
                title: t.cloudTitle,
                subtitle: _cloudSubtitle(),
                onTap: () {
                  Navigator.of(sheet).pop();
                  tool('servers');
                },
              ),
            ]),
          ],
        ),
      );

  String _sortLabel() => switch (Prefs.get<String>('files.sort')) {
        'date' => t.filesSortByDate,
        'size' => t.filesSortBySize,
        'type' => t.filesSortByType,
        _ => t.filesSortByName,
      };

  /// The ⋮ of the open folder is about how it is shown; everything new comes from «+».
  void _folderMenu(List<FileEntry> list, bool fold) {
    final parentPath = path.join('/');
    final subtitle = parentPath.isEmpty ? placeTitle : '$placeTitle / $parentPath';
    showGlassSheet<void>(
      context,
      title: t.filesFolderMenuTitle,
      subtitle: subtitle,
      body: (sheet) {
        void then(VoidCallback fn) {
          Navigator.of(sheet).pop();
          fn();
        }
        final allSelected = list.isNotEmpty && selected.length == list.length;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            menuSection(t.filesMenuGroupView, [
              GlassRow(
                icon: 'sort',
                title: t.filesSortTitle,
                subtitle: _sortLabel(),
                onTap: () => then(() => sortMenu(context)),
              ),
              if (list.isNotEmpty)
                GlassRow(
                  icon: 'check',
                  title: allSelected ? t.filesMenuClearSelection : t.filesMenuSelectAll,
                  onTap: () => then(() => setState(() {
                    if (allSelected) {
                      selected.clear();
                    } else {
                      selected.addAll(list.map((e) => e.id));
                    }
                    _syncSelecting();
                  })),
                ),
              GlassRow(
                icon: 'eye',
                title: t.settingsHiddenFilesTitle,
                subtitle: Prefs.get<bool>('files.hidden') ? t.settingsHiddenFilesSub : t.settingsHiddenFilesOff,
                onTap: () => then(() => Prefs.set('files.hidden', !Prefs.get<bool>('files.hidden'))),
              ),
              if (fold)
                GlassRow(
                  icon: 'copy',
                  title: t.filesDualPane,
                  onTap: () => then(() => setState(() => dual = !dual)),
                ),
            ]),
            menuSection(t.filesMenuGroupTools, [
              GlassRow(
                icon: 'search',
                title: t.filesSearchEverywhere,
                onTap: () => then(() => tool('search')),
              ),
              GlassRow(
                icon: 'refresh',
                title: t.filesMenuRefresh,
                onTap: () => then(() {
                  widget.core.invalidateListings();
                  setState(() {});
                }),
              ),
            ]),
            if (widget.core.isRemovableVolume(place))
              menuSection(t.driveActionsGroup, [
                GlassRow(
                  icon: 'usb',
                  title: t.driveManageAction,
                  subtitle: t.driveManageSub,
                  tint: Palette.sand,
                  onTap: () => then(() => unawaited(showRemovableDriveSheet(
                    context,
                    widget.core,
                    place,
                    placeTitle,
                    widget.onNotice,
                    onEjected: () {
                      if (mounted) _leaveToHub();
                    },
                  ))),
                ),
              ]),
            if (widget.core.isConnectedFolder(place))
              menuSection(t.filesPlacesSection, [
                GlassRow(
                  icon: 'x',
                  title: t.placeDisconnectAction,
                  subtitle: t.placeDisconnectSub,
                  tint: Palette.sand,
                  onTap: () => then(() => unawaited(_showConnectedFolderSheet(place, placeTitle))),
                ),
              ]),
          ],
        );
      },
    );
  }

  Future<void> _showConnectedFolderSheet(String placeId, String title) async {
    final confirmed = await showGlassSheet<bool>(
      context,
      title: t.placeDisconnectConfirmTitle(title),
      subtitle: t.placeDisconnectSub,
      body: (sheet) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Glass2(
            depth: 1,
            radius: 16,
            padding: const EdgeInsets.all(13),
            child: Text(t.placeDisconnectConfirmBody, style: ts(12.5, color: Palette.faint, height: 1.4)),
          ),
          const SizedBox(height: 12),
          AccentButton(
            label: t.placeDisconnectAction,
            icon: 'x',
            onTap: () => Navigator.of(sheet).pop(true),
          ),
          const SizedBox(height: 8),
          GhostButton(
            label: t.commonCancel,
            onTap: () => Navigator.of(sheet).pop(false),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    try {
      await widget.core.disconnectFolder(placeId);
      if (!mounted) return;
      if (!_inHub && place == placeId) {
        _leaveToHub();
      } else {
        setState(() {});
      }
      widget.onNotice(t.placeDisconnectedNotice(title));
    } catch (e, st) {
      if (mounted) {
        notifyError(
          layer: 'files',
          code: 'FOLDER_DISCONNECT_FAIL',
          summary: t.commonOperationFailed,
          error: e,
          stack: st,
        );
      }
    }
  }

  Future<void> _attach() async {
    final live = widget.core;
    try {
      final storageAccess = Device.current.storageAccess;
      if (storageAccess != null) {
        if (live.storageNeeded.value) {
          // In "selected folders only" (SAF) mode, pick a folder directly via Android SAF.
          final saf = await storageAccess.pickSafFolder();
          if (saf == null || !mounted) return;
          final id = await live.attachSafFolder(saf.uri, saf.label);
          if (mounted) {
            setState(() {
              place = id;
              path.clear();
              forward.clear();
              _inHub = false;
            });
            widget.onNotice(t.safConnectedNotice(placeTitle.isNotEmpty ? placeTitle : saf.label));
          }
          return;
        }
        final picked = await pickFolder(context, live, title: t.filesConnectFolder, action: t.commonConnect);
        if (picked == null || !mounted) return;
        final (placeId, folderPath) = picked;
        final absPath = live.localPathSync(placeId, folderPath);
        if (absPath == null || absPath.isEmpty) {
          widget.onNotice(t.filesCannotConnectFolder);
          return;
        }
        final id = await live.attachFolderAt(absPath);
        if (mounted) {
          setState(() {
            place = id;
            path.clear();
            forward.clear();
            _inHub = false;
          });
          widget.onNotice(t.filesConnectedPlace(placeTitle));
        }
        return;
      }
      final id = await live.attachFolder();
      if (id != null && mounted) {
        setState(() {
          place = id;
          path.clear();
          forward.clear();
          _inHub = false;
        });
        widget.onNotice(t.filesConnectedPlace(placeTitle));
      }
    } catch (e, st) {
      if (mounted) {
        notifyError(
          layer: 'files',
          code: 'FOLDER_ATTACH_FAIL',
          summary: t.filesCannotConnectFolder,
          error: e,
          stack: st,
        );
      }
    }
  }

  void tool(String id) => openTool(context, id, widget.core, widget.onNotice);

  void _sheet(FileEntry e, List<FileEntry> list) => unawaited(_openSheet(e, list));

  Future<void> _openSheet(FileEntry e, List<FileEntry> list) async {
    final isArchive = !e.folder && archiveExtensions.contains(e.extension);
    final hasMetadata = !e.folder && isMetadataDocument(e.name);
    final canEncrypt = !e.folder && e.extension != 'paranoic';
    final isVault = e.folder && await widget.core.isVaultFolder(place, e.id);
    if (!mounted) return;

    Widget actionRow(BuildContext sheet, FileAction action, {Color? tint, String? title, String? subtitle}) => GlassRow(
          icon: action.icon,
          title: title ?? action.title,
          subtitle: subtitle,
          tint: tint ?? (action == FileAction.delete ? const Color(0xFFFFB4A8) : null),
          onTap: () {
            Navigator.of(sheet).pop();
            switch (action) {
              case FileAction.open:
                open(e, list);
              case FileAction.select:
                toggle(e);
              default:
                act(action, [e]);
            }
          },
        );

    showGlassSheet<void>(
      context,
      title: e.name,
      subtitle: e.detail,
      body: (sheet) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          menuSection(t.filesMenuGroupOpen, [
            actionRow(sheet, FileAction.open),
            if (isArchive)
              GlassRow(
                icon: 'archive',
                title: t.archivesExtractEllipsis,
                onTap: () {
                  Navigator.of(sheet).pop();
                  unawaited(extractArchiveInPlace(context, widget.core, place, e, widget.onNotice));
                },
              ),
            if (!e.folder) actionRow(sheet, FileAction.openWith),
            if (!e.folder) actionRow(sheet, FileAction.share),
          ]),
          menuSection(t.filesMenuGroupOrganize, [
            actionRow(sheet, FileAction.select),
            actionRow(sheet, FileAction.copy, subtitle: isVault ? t.vaultCopyOnlyHint : null),
            if (!isVault) actionRow(sheet, FileAction.move),
            actionRow(sheet, FileAction.rename),
            actionRow(sheet, FileAction.favourite,
                title: widget.core.isFavourite(place, e.id) ? t.filesRemoveFromFavorites : null),
          ]),
          menuSection(t.filesMenuGroupProtect, [
            if (canEncrypt) actionRow(sheet, FileAction.encrypt, tint: Palette.green),
            if (hasMetadata)
              GlassRow(
                icon: 'shield',
                title: t.viewerDocMetaAction,
                subtitle: t.viewerDocMetaSub,
                tint: Palette.blue,
                onTap: () {
                  Navigator.of(sheet).pop();
                  unawaited(showDocumentMetadataSheet(context, widget.core.services, place, e.id, e.name, widget.onNotice));
                },
              ),
            if (!e.folder) actionRow(sheet, FileAction.toVault, tint: Palette.green),
            actionRow(sheet, FileAction.archive),
          ]),
          menuSection(t.filesMenuGroupOther, [
            actionRow(sheet, FileAction.properties),
            actionRow(sheet, FileAction.delete),
          ]),
        ],
      ),
    );
  }
}
