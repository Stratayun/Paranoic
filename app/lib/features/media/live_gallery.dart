import 'package:paranoic/features/files/file_actions.dart' show toggleFavourites;
import 'package:paranoic/features/files/share_sheet.dart';
import 'package:paranoic/features/files/delete_flow.dart';
import 'dart:async';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import 'package:paranoic/core/live_core.dart';
import 'package:paranoic/design/controls.dart';
import 'package:paranoic/design/glass2.dart';
import 'package:paranoic/design/haptics.dart';
import 'package:paranoic/design/icons.dart';
import 'package:paranoic/design/notice.dart';
import 'package:paranoic/design/prefs.dart';
import 'package:paranoic/design/space_switch.dart';
import 'package:paranoic/design/pressable.dart';
import 'package:paranoic/design/theme.dart';
import 'package:paranoic/design/tool_page.dart';
import 'package:paranoic/features/files/folder_picker.dart';
import 'package:paranoic/features/photo/photo_viewer.dart' show photoFlightShuttle;
import 'package:paranoic/features/settings/settings_screen.dart' show Segmented;
import 'package:paranoic/features/viewers/archive_viewer.dart' show RoundCheck;
import 'package:paranoic/features/viewers/live_viewers.dart';
import 'package:paranoic/services/local_image.dart';
import 'package:paranoic/services/media_tools.dart';
import 'package:paranoic/services/thumb_queue.dart';
import 'package:paranoic/design/l10n.dart';

/// Media on the real core: photos, videos and audio from every place, by day or by folder (albums).
/// Supports search, multi-sort, source folder exclusions, long-press multi-select batch actions,
/// metadata-clean copies, and virtualized LIFO thumbnail loading.
class LiveGallery extends StatefulWidget {
  const LiveGallery({super.key, required this.core, required this.onNotice, this.initialFilter, this.bottomInset = 0});
  final LiveCore core;
  final void Function(String) onNotice;
  final String? initialFilter;
  final double bottomInset;

  @override
  State<LiveGallery> createState() => _LiveGalleryState();
}

class _LiveGalleryState extends State<LiveGallery> {
  /// all, photo, video, audio, albums or favorites.
  late String filter = widget.initialFilter ?? 'all';

  static String _filterTitle(String id) => switch (id) {
        'photo' => t.categoryPhoto,
        'video' => t.categoryVideo,
        'audio' => t.categoryAudio,
        'albums' => t.mediaAlbums,
        'favorites' => t.labelFavorites,
        _ => t.mediaAll,
      };
  List<MediaFile>? _spaceSource;
  String? _spaceMode;
  List<MediaFile> _spaceAll = const [];
  bool _autoSwitchedSpace = false;

  @override
  void didUpdateWidget(covariant LiveGallery oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.initialFilter != oldWidget.initialFilter && widget.initialFilter != null) {
      filter = widget.initialFilter!;
      _autoSwitchedSpace = false;
    }
  }

  bool _matchesFilter(MediaFile m) => switch (filter) {
        'photo' => m.photo,
        'video' => m.video,
        'audio' => m.audio,
        'favorites' => widget.core.favouriteKeys.contains('${m.file.placeId}\u0000${m.file.path}'),
        _ => m.photo || m.video || m.audio,
      };

  void _maybeAutoSwitchSpace(List<MediaFile> source, bool ready) {
    if (_autoSwitchedSpace || !ready || source.isEmpty) return;
    if (spaceOf('spaces.media') != 'device') {
      _autoSwitchedSpace = true;
      return;
    }
    final hasDevice = source.any((m) => widget.core.inSpace(m.file.placeId, 'device') && _matchesFilter(m));
    final hasApp = source.any((m) => widget.core.inSpace(m.file.placeId, 'app') && _matchesFilter(m));
    if (!hasDevice && hasApp) {
      _autoSwitchedSpace = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && spaceOf('spaces.media') == 'device') {
          Prefs.set('spaces.media', 'app');
        }
      });
    } else if (hasDevice) {
      _autoSwitchedSpace = true;
    }
  }

  /// The media of the branch chosen above («На устройстве» / «В приложении»), the same list while nothing changed.
  List<MediaFile> _inSpace(List<MediaFile> source) {
    final mode = spaceOf('spaces.media');
    if (!identical(source, _spaceSource) || mode != _spaceMode) {
      _spaceSource = source;
      _spaceMode = mode;
      _spaceAll = [for (final m in source) if (widget.core.inSpace(m.file.placeId, mode)) m];
    }
    return _spaceAll;
  }
  /// On a wide screen a tapped photo shows in the side panel first.
  MediaFile? focused;
  bool wide = false;
  late Future<List<MediaFile>> items = widget.core.media();

  bool _searching = false;
  final _searchCtrl = TextEditingController();
  final _selected = <String>{};
  bool _batchBusy = false;
  String? _batchStatus;

  // Memoized view derivation so unrelated rebuilds do not re-filter/re-group 5,000+ entries.
  List<MediaFile>? _lastAll;
  String? _lastFilter;
  String? _lastSort;
  bool? _lastByDay;
  String? _lastQuery;
  String? _lastExcludedKey;
  Set<String>? _lastFavs;
  List<MediaFile> _cachedShown = const [];
  List<(String, List<MediaFile>)> _cachedGroups = const [];
  List<(String, List<MediaFile>)> _cachedAlbums = const [];
  Map<String, MediaFile> _byId = const {};

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  static String _folderKey(MediaFile m) => '${m.place}/${m.file.parent}';

  static String _day(int ms) {
    if (ms == 0) return t.galleryNoDate;
    final d = DateTime.fromMillisecondsSinceEpoch(ms);
    final now = DateTime.now();
    final days = DateTime(now.year, now.month, now.day).difference(DateTime(d.year, d.month, d.day)).inDays;
    if (days == 0) return t.commonToday;
    if (days == 1) return t.commonYesterday;
    final months = [t.monthJanFull, t.monthFebFull, t.monthMarFull, t.monthAprFull, t.monthMayFull, t.monthJunFull, t.monthJulFull, t.monthAugFull, t.monthSepFull, t.monthOctFull, t.monthNovFull, t.monthDecFull];
    return '${d.day} ${months[d.month - 1]}${d.year == now.year ? '' : ' ${d.year}'}';
  }

  String _effectiveSort() {
    final s = Prefs.get<String>('media.sort');
    if (s == 'dateDesc' && !Prefs.get<bool>('media.newestFirst')) return 'dateAsc';
    return s;
  }

  void _ensureDerived(List<MediaFile> all) {
    final sortMode = _effectiveSort();
    final byDay = Prefs.get<bool>('media.byDay');
    final favs = widget.core.favouriteKeys;
    final excludedList = Prefs.get<List<String>>('media.excludedFolders');
    final excludedKey = excludedList.join('\u0000');
    final q = _searching ? _searchCtrl.text.trim().toLowerCase() : '';
    if (identical(_lastAll, all) &&
        _lastFilter == filter &&
        _lastSort == sortMode &&
        _lastByDay == byDay &&
        _lastQuery == q &&
        _lastExcludedKey == excludedKey &&
        identical(_lastFavs, favs)) {
      return;
    }
    _lastAll = all;
    _lastFilter = filter;
    _lastSort = sortMode;
    _lastByDay = byDay;
    _lastQuery = q;
    _lastExcludedKey = excludedKey;
    _lastFavs = favs;

    final excluded = excludedList.toSet();
    final byId = <String, MediaFile>{};
    final visibleAll = <MediaFile>[];
    for (final m in all) {
      byId[m.file.id] = m;
      if (excluded.contains(_folderKey(m))) continue;
      if (q.isNotEmpty) {
        final hay = '${m.file.name} ${m.folder} ${m.place}'.toLowerCase();
        if (!hay.contains(q)) continue;
      }
      visibleAll.add(m);
    }
    _byId = byId;

    final shown = <MediaFile>[
      for (final m in visibleAll)
        if (switch (filter) {
          'photo' => m.photo,
          'video' => m.video,
          'audio' => m.audio,
          'favorites' => favs.contains('${m.file.placeId}\u0000${m.file.path}'),
          _ => m.photo || m.video,
        }) m,
    ];
    switch (sortMode) {
      case 'dateAsc':
        shown.sort((a, b) => a.modifiedMs.compareTo(b.modifiedMs));
      case 'nameAsc':
        shown.sort((a, b) => a.file.name.toLowerCase().compareTo(b.file.name.toLowerCase()));
      case 'sizeDesc':
        shown.sort((a, b) => b.bytes.compareTo(a.bytes));
      default:
        shown.sort((a, b) => b.modifiedMs.compareTo(a.modifiedMs));
    }
    _cachedShown = shown;

    final groups = <(String, List<MediaFile>)>[];
    final groupByDay = byDay && (sortMode == 'dateDesc' || sortMode == 'dateAsc');
    if (groupByDay) {
      for (final m in shown) {
        final day = _day(m.modifiedMs);
        if (groups.isEmpty || groups.last.$1 != day) groups.add((day, []));
        groups.last.$2.add(m);
      }
    } else if (shown.isNotEmpty) {
      final heading = switch (sortMode) {
        'nameAsc' => t.filesSortByName,
        'sizeDesc' => t.gallerySortLargest,
        _ => t.galleryAllShots,
      };
      groups.add((heading, shown));
    }
    _cachedGroups = groups;

    final albums = <String, List<MediaFile>>{};
    for (final m in visibleAll) {
      if (m.photo || m.video) albums.putIfAbsent(_folderKey(m), () => []).add(m);
    }
    final albumEntries = albums.entries.toList()..sort((a, b) => b.value.length.compareTo(a.value.length));
    _cachedAlbums = [for (final e in albumEntries) (e.key, e.value)];
  }

  void _toggleSelect(MediaFile m) {
    Haptics.tap();
    setState(() {
      if (!_selected.remove(m.file.id)) _selected.add(m.file.id);
    });
  }

  List<MediaFile> _selectedItems() => [
        for (final id in _selected) ?_byId[id],
      ];

  Future<void> _open(MediaFile m, List<MediaFile> all) async {
    if (_selected.isNotEmpty) {
      _toggleSelect(m);
      return;
    }
    widget.core.rememberFile(m.file.placeId, m.file.path);
    if (m.audio) {
      openLiveAudio(context, name: m.file.name, open: m.file.openMedia, bytes: m.bytes, spot: m.file.readingSpot);
      return;
    }
    if (m.video) {
      pushTool(context, LiveMediaPlayer(name: m.file.name, video: true, open: m.file.openMedia, bytes: m.bytes, spot: m.file.readingSpot));
      return;
    }
    final localPath = widget.core.localPathSync(m.file.placeId, m.file.path);
    final localProv = localPath == null ? null : localFileImageProvider(localPath, maxSide: 320);
    if (!m.hasPhotoPreview && localProv == null) {
      final file = m.file;
      pushTool(context, ToolScaffold(title: file.name, body: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(t.galleryPreviewUnavailable(m.extension.toUpperCase()), style: ts(14, color: Palette.faint)),
        const SizedBox(height: 12),
        AccentButton(label: t.commonOpenInOtherApp, icon: 'share', onTap: () async {
          final opened = await widget.core.services.openWith(file.placeId, file.path).catchError((_) => false);
          if (!opened && mounted) widget.onNotice(t.galleryOpenOtherFailed);
        }),
      ])));
      return;
    }
    final photos = all.where((x) => x.hasPhotoPreview || (x.photo && widget.core.localPathSync(x.file.placeId, x.file.path) != null)).toList();
    // Instant synchronous cache peek (0 ms) so opening a far-scrolled photo never waits behind the thumb queue.
    final preview = localProv != null ? null : widget.core.peekMediaThumb(m);
    if (!mounted) return;
    Navigator.of(context).push(livePhotoRoute(LivePhotoViewer(
      files: [for (final p in photos) p.file],
      start: photos.indexOf(m).clamp(0, photos.length - 1),
      preview: preview,
      previewProvider: localProv,
    )));
  }

  Future<void> _importMedia() async {
    final picked = await pickPlaceFiles(context, widget.core, title: t.galleryImportTitle, action: t.fileSelect);
    if (picked == null || picked.isEmpty || !mounted) return;
    final target = await pickFolder(context, widget.core, title: t.galleryImportDest, action: t.galleryImportHere);
    if (target == null || !mounted) return;
    final (toPlace, folder) = target;
    var ok = 0;
    Object? firstErr;
    StackTrace? firstSt;
    final added = <(String, String)>[];
    for (final (fromPlace, path) in picked) {
      final name = path.split('/').last;
      try {
        await widget.core.services.transfer(fromPlace, path, toPlace, folder, name, move: false);
        added.add((toPlace, folder.isEmpty ? name : '$folder/$name'));
        ok++;
      } catch (e, st) {
        firstErr ??= e;
        firstSt ??= st;
      }
    }
    if (added.isNotEmpty) await widget.core.notifyMediaAdded(added);
    if (!mounted) return;
    setState(() => items = widget.core.refreshMedia());
    if (firstErr != null) {
      notifyError(
        layer: 'media',
        code: 'MEDIA_IMPORT_FAIL',
        summary: ok == 0 ? t.galleryImportFailed : t.galleryImportedPartial(ok, picked.length),
        error: firstErr,
        stack: firstSt,
      );
    } else {
      Haptics.success();
      widget.onNotice(t.galleryImportedCount(ok));
    }
  }

  Future<void> _batchTransfer({required bool move}) async {
    final chosen = _selectedItems();
    if (chosen.isEmpty || _batchBusy) return;
    final target = await pickFolder(
      context,
      widget.core,
      title: move ? t.galleryMoveCount(chosen.length) : t.galleryCopyCount(chosen.length),
      action: move ? t.filesMoveHere : t.filesCopyHere,
    );
    if (target == null || !mounted) return;
    final (toPlace, folder) = target;
    setState(() {
      _batchBusy = true;
      _batchStatus = move ? t.galleryMoveStart(chosen.length) : t.galleryCopyStart(chosen.length);
    });
    var ok = 0;
    Object? firstErr;
    StackTrace? firstSt;
    final removed = <(String, String)>[];
    final added = <(String, String)>[];
    for (var i = 0; i < chosen.length; i++) {
      final m = chosen[i];
      try {
        await widget.core.services.transfer(m.file.placeId, m.file.path, toPlace, folder, m.file.name, move: move);
        added.add((toPlace, folder.isEmpty ? m.file.name : '$folder/${m.file.name}'));
        if (move) removed.add((m.file.placeId, m.file.path));
        ok++;
      } catch (e, st) {
        firstErr ??= e;
        firstSt ??= st;
      }
      if (mounted && (i == chosen.length - 1 || i % 3 == 0)) {
        setState(() => _batchStatus = move
            ? t.galleryMoveProgress(i + 1, chosen.length)
            : t.galleryCopyProgress(i + 1, chosen.length));
      }
    }
    if (removed.isNotEmpty) {
      widget.core.evictMediaByIds({for (final (p, path) in removed) '$p/$path'});
      await widget.core.notifyMediaRemoved(removed);
    }
    if (added.isNotEmpty) await widget.core.notifyMediaAdded(added);
    if (!mounted) return;
    setState(() {
      _batchBusy = false;
      _batchStatus = null;
      _selected.clear();
      if (added.isNotEmpty) items = widget.core.refreshMedia();
    });
    if (firstErr != null) {
      notifyError(
        layer: 'media',
        code: move ? 'MEDIA_MOVE_FAIL' : 'MEDIA_COPY_FAIL',
        summary: move ? t.galleryMovedPartial(ok, chosen.length) : t.galleryCopiedPartial(ok, chosen.length),
        error: firstErr,
        stack: firstSt,
      );
    } else {
      Haptics.success();
      widget.onNotice(move ? t.galleryMovedCount(ok) : t.galleryCopiedCount(ok));
    }
  }

  Future<void> _batchDelete() async {
    final chosen = _selectedItems();
    if (chosen.isEmpty || _batchBusy) return;
    setState(() => _batchBusy = true);
    try {
      final ok = await deleteItems(context, widget.core, [for (final m in chosen) (place: m.file.placeId, path: m.file.path, folder: false)]);
      if (ok && mounted) {
        _selected.clear();
        Haptics.success();
        widget.onNotice(t.filesDeletedItem(chosen.length));
      }
    } catch (e, st) {
      if (mounted) _selected.clear();
      notifyError(layer: 'media', code: 'MEDIA_DELETE_FAIL', summary: t.filesDeleteIncomplete, error: e, stack: st);
    } finally {
      if (mounted) setState(() { _batchBusy = false; items = widget.core.media(); });
    }
  }

  Future<void> _batchStripMetadata() async {
    final chosen = _selectedItems().where((m) => m.hasPhotoPreview || m.video).toList();
    if (chosen.isEmpty || _batchBusy) {
      widget.onNotice(t.gallerySelectMediaForClean);
      return;
    }
    if (!MediaTools.supported) {
      widget.onNotice(t.galleryCleanAndroidOnly);
      return;
    }
    setState(() {
      _batchBusy = true;
      _batchStatus = t.galleryCleanStart(chosen.length);
    });
    widget.onNotice(t.galleryCleanCreating(chosen.length));
    var ok = 0;
    Object? firstErr;
    StackTrace? firstSt;
    for (var i = 0; i < chosen.length; i++) {
      final m = chosen[i];
      try {
        if (m.video) {
          await MediaTools.stripVideoMetadata(widget.core.services, m.file.placeId, m.file.path);
        } else {
          await MediaTools.stripPhotoMetadata(widget.core.services, m.file.placeId, m.file.path);
        }
        ok++;
      } catch (e, st) {
        firstErr ??= e;
        firstSt ??= st;
      }
      if (mounted) {
        setState(() => _batchStatus = t.galleryCleanProgress(i + 1, chosen.length));
      }
    }
    if (!mounted) return;
    setState(() {
      _batchBusy = false;
      _batchStatus = null;
      _selected.clear();
      items = widget.core.refreshMedia();
    });
    if (firstErr != null) {
      notifyError(
        layer: 'media',
        code: 'MEDIA_EXIF_FAIL',
        summary: t.galleryCleanPartial(ok, chosen.length),
        error: firstErr,
        stack: firstSt,
      );
    } else {
      Haptics.success();
      widget.onNotice(t.galleryCleanDone(ok));
    }
  }

  Future<void> _batchFavourite() async {
    final chosen = _selectedItems();
    if (chosen.isEmpty) return;
    await toggleFavourites(widget.core, [for (final m in chosen) (m.file.placeId, m.file.path)], widget.onNotice);
    if (mounted) setState(_selected.clear);
  }

  void _openMediaOptions(List<MediaFile> all) {
    final folderCounts = <String, (String, String, int, bool)>{};
    for (final m in all) {
      final key = _folderKey(m);
      final prev = folderCounts[key];
      final hasAudio = (prev?.$4 ?? false) || m.audio;
      folderCounts[key] = (m.folder, m.place, (prev?.$3 ?? 0) + 1, hasAudio);
    }
    final folders = folderCounts.entries.toList()
      ..sort((a, b) {
        if (filter == 'audio' && a.value.$4 != b.value.$4) return a.value.$4 ? -1 : 1;
        return b.value.$3.compareTo(a.value.$3);
      });

    showGlassSheet<void>(
      context,
      title: t.gallerySortAndSettings,
      subtitle: t.galleryMediaSection,
      body: (sheet) => StatefulBuilder(builder: (context, set) {
        final sortMode = _effectiveSort();
        final excluded = Prefs.get<List<String>>('media.excludedFolders');
        void setSort(Object v) {
          final mode = v as String;
          Prefs.set('media.sort', mode);
          if (mode == 'dateDesc') Prefs.set('media.newestFirst', true);
          if (mode == 'dateAsc') Prefs.set('media.newestFirst', false);
          set(() {});
        }
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(t.filesSortTitle, style: ts(13, weight: FontWeight.w600)),
          const SizedBox(height: 8),
          Segmented(
            options: [
              ('dateDesc', t.gallerySortNewest),
              ('dateAsc', t.gallerySortOldest),
              ('nameAsc', t.commonName),
              ('sizeDesc', t.filesPropSize),
            ],
            value: sortMode,
            onChanged: setSort,
          ),
          const SizedBox(height: 14),
          Text(t.galleryGridView, style: ts(13, weight: FontWeight.w600)),
          const SizedBox(height: 8),
          Segmented(
            options: [(3, t.galleryGrid3), (4, t.galleryGrid4), (5, t.galleryGrid5)],
            value: Prefs.get<int>('media.columns'),
            onChanged: (v) { Prefs.set('media.columns', v); set(() {}); },
          ),
          const SizedBox(height: 10),
          GlassList(children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              child: Row(children: [
                Expanded(child: Text(t.galleryGroupByDay, style: ts(13.5, weight: FontWeight.w500))),
                GlassSwitch(value: Prefs.get<bool>('media.byDay'), onChanged: (v) { Prefs.set('media.byDay', v); set(() {}); }),
              ]),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              child: Row(children: [
                Expanded(child: Text(t.galleryMuteVideos, style: ts(13.5, weight: FontWeight.w500))),
                GlassSwitch(value: Prefs.get<bool>('media.muted'), onChanged: (v) { Prefs.set('media.muted', v); set(() {}); }),
              ]),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              child: Row(children: [
                Expanded(child: Text(t.galleryShowPhotoInfo, style: ts(13.5, weight: FontWeight.w500))),
                GlassSwitch(value: Prefs.get<bool>('media.details'), onChanged: (v) { Prefs.set('media.details', v); set(() {}); }),
              ]),
            ),
          ]),
          const SizedBox(height: 14),
          Row(children: [
            Expanded(child: Text(t.gallerySourceFolders, style: ts(13, weight: FontWeight.w600))),
            if (excluded.isNotEmpty)
              Pressable(
                onTap: () { Prefs.set('media.excludedFolders', <String>[]); set(() {}); },
                child: Text(t.galleryShowAllHidden(excluded.length), style: ts(11.5, color: Palette.accent)),
              ),
          ]),
          const SizedBox(height: 4),
          Text(t.gallerySourceFoldersHint,
              style: ts(11.5, color: Palette.faint)),
          const SizedBox(height: 8),
          if (folders.isEmpty)
            Text(t.galleryFoldersAfterScan, style: ts(12, color: Palette.faint))
          else
            GlassList(children: [
              for (final entry in folders.take(24))
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                  child: Row(children: [
                    RefIcon(entry.value.$4 ? 'audioCat' : 'folder', size: 17,
                        color: excluded.contains(entry.key) ? Palette.faint : Palette.accent),
                    const SizedBox(width: 10),
                    Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(entry.value.$1, maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(13.5, weight: FontWeight.w500)),
                      Text(t.commonKindFilesCount(entry.value.$2, entry.value.$3), style: ts(11, color: Palette.faint)),
                    ])),
                    GlassSwitch(
                      value: !excluded.contains(entry.key),
                      onChanged: (show) {
                        final next = show
                            ? [for (final k in excluded) if (k != entry.key) k]
                            : [...excluded, entry.key];
                        Prefs.set('media.excludedFolders', next);
                        set(() {});
                      },
                    ),
                  ]),
                ),
            ]),
        ]);
      }),
    );
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Listenable.merge([widget.core.changes, widget.core.storageNeeded, Prefs.values]),
        builder: (context, _) => _build(context),
      );

  Widget _build(BuildContext context) {
    items = widget.core.media();
    return LayoutBuilder(builder: (context, box) {
      wide = box.maxWidth >= 860;
      final columns = box.maxWidth >= 1000 ? 5 : box.maxWidth >= 700 ? 4 : Prefs.get<int>('media.columns');
      final selecting = _selected.isNotEmpty;
      final main = Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6),
        child: FutureBuilder<List<MediaFile>>(
          future: items,
          builder: (context, snap) {
            final source = widget.core.mediaCache ?? snap.data ?? const <MediaFile>[];
            final ready = snap.connectionState == ConnectionState.done || widget.core.mediaCache != null;
            _maybeAutoSwitchSpace(source, ready);
            final all = _inSpace(source);
            _ensureDerived(all);
            final shown = _cachedShown;
            final excludedCount = Prefs.get<List<String>>('media.excludedFolders').length;
            var deviceCount = 0;
            var appCount = 0;
            if (ready) {
              for (final m in source) {
                if (widget.core.inSpace(m.file.placeId, 'app')) {
                  appCount++;
                } else {
                  deviceCount++;
                }
              }
            }
            return Stack(children: [
              CustomScrollView(
                scrollCacheExtent: const ScrollCacheExtent.pixels(360),
                slivers: [
                  SliverToBoxAdapter(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      if (!selecting) ...[
                        Padding(
                          padding: const EdgeInsets.fromLTRB(4, 4, 4, 10),
                          child: SpaceSwitch(
                            prefKey: 'spaces.media',
                            deviceCount: ready ? deviceCount : null,
                            appCount: ready ? appCount : null,
                          ),
                        ),
                        Builder(builder: (context) {
                          final favKeys = widget.core.favouriteKeys;
                          final favCount = all.where((m) => favKeys.contains('${m.file.placeId}\u0000${m.file.path}')).length;
                          final tiles = <(String key, String icon, int count, Color color)>[
                            ('all', 'grid', all.where((m) => m.photo || m.video).length, Palette.text),
                            ('photo', 'photoCat', all.where((m) => m.photo).length, Palette.green),
                            ('video', 'videoCat', all.where((m) => m.video).length, Palette.blue),
                            ('audio', 'audioCat', all.where((m) => m.audio).length, Palette.sand),
                            ('albums', 'folder', _cachedAlbums.length, Palette.accent),
                            ('favorites', 'star', favCount, Palette.sand),
                          ];
                          final oneRow = box.maxWidth >= 640;
                          Widget tileCard((String, String, int, Color) tile) => Expanded(
                                child: Pressable(
                                  onTap: () => setState(() {
                                    filter = tile.$1;
                                    _selected.clear();
                                  }),
                                  child: Glass2(
                                    depth: 1,
                                    radius: 18,
                                    tint: filter == tile.$1 ? Palette.accentWash : null,
                                    padding: const EdgeInsets.all(10),
                                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                      Row(children: [
                                        Container(
                                          width: 28,
                                          height: 28,
                                          decoration: BoxDecoration(
                                            borderRadius: BorderRadius.circular(9),
                                            color: Palette.text.withValues(alpha: .07),
                                            border: Border.all(color: Palette.text.withValues(alpha: .15)),
                                          ),
                                          child: Center(child: RefIcon(tile.$2, size: 14, color: tile.$4)),
                                        ),
                                        const Spacer(),
                                        Text('${tile.$3}', style: ts(15, height: 16, weight: FontWeight.w700)),
                                      ]),
                                      const SizedBox(height: 6),
                                      Text(
                                        _filterTitle(tile.$1),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: ts(11, weight: FontWeight.w500, color: filter == tile.$1 ? Palette.text : Palette.faint),
                                      ),
                                    ]),
                                  ),
                                ),
                              );
                          if (oneRow) {
                            return Row(children: [
                              for (var i = 0; i < tiles.length; i++) ...[
                                if (i > 0) const SizedBox(width: 8),
                                tileCard(tiles[i]),
                              ],
                            ]);
                          }
                          return Column(children: [
                            Row(children: [
                              tileCard(tiles[0]),
                              const SizedBox(width: 8),
                              tileCard(tiles[1]),
                              const SizedBox(width: 8),
                              tileCard(tiles[2]),
                            ]),
                            const SizedBox(height: 8),
                            Row(children: [
                              tileCard(tiles[3]),
                              const SizedBox(width: 8),
                              tileCard(tiles[4]),
                              const SizedBox(width: 8),
                              tileCard(tiles[5]),
                            ]),
                          ]);
                        }),
                        const SizedBox(height: 12),
                      ],
                      if (selecting)
                        PageTitle(
                          t.commonSelectedColon(_selected.length),
                          subtitle: _batchBusy ? (_batchStatus ?? t.commonWorking) : t.galleryMultiSelectHint,
                          trailing: Row(children: [
                            _Icon('check', () => setState(() {
                              if (_selected.length == shown.length) {
                                _selected.clear();
                              } else {
                                _selected.addAll([for (final m in shown) m.file.id]);
                              }
                            })),
                            _Icon('x', () => setState(_selected.clear)),
                          ]),
                        )
                      else
                        Padding(
                          padding: const EdgeInsets.only(bottom: 10),
                          child: Row(children: [
                            Expanded(
                              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                Text(filter == 'all' ? t.galleryRecentMedia : _filterTitle(filter), style: ts(14.5, weight: FontWeight.w700)),
                                if (excludedCount > 0)
                                  Text(t.galleryHiddenFoldersCount(excludedCount), style: ts(11, color: Palette.faint)),
                              ]),
                            ),
                            _Icon('search', () => setState(() {
                              _searching = !_searching;
                              if (!_searching) _searchCtrl.clear();
                            }), active: _searching),
                            _Icon('upload', () => unawaited(_importMedia())),
                            _Icon('refresh', () => setState(() => items = widget.core.refreshMedia())),
                            _Icon('sort', () => _openMediaOptions(all)),
                          ]),
                        ),
                      AnimatedSize(
                        duration: const Duration(milliseconds: 180),
                        child: _searching
                            ? Padding(
                                padding: const EdgeInsets.only(bottom: 10),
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
                                        contentPadding: const EdgeInsets.symmetric(vertical: 11),
                                        hintText: t.gallerySearchHint,
                                        hintStyle: ts(13.5, color: Palette.faint),
                                      ),
                                    )),
                                    if (_searchCtrl.text.isNotEmpty)
                                      Pressable(
                                        onTap: () => setState(_searchCtrl.clear),
                                        child: Padding(padding: const EdgeInsets.all(6), child: RefIcon('x', size: 16, color: Palette.faint)),
                                      ),
                                  ]),
                                ),
                              )
                            : const SizedBox.shrink(),
                      ),
                    ]),
                  ),
                  if (snap.connectionState != ConnectionState.done && widget.core.mediaCache == null)
                    const SliverToBoxAdapter(child: Padding(padding: EdgeInsets.all(30), child: Center(child: CircularProgressIndicator())))
                  else if (filter == 'albums')
                    ..._albumSlivers(_cachedAlbums, columns)
                  else if (shown.isEmpty)
                    SliverToBoxAdapter(
                      child: Padding(padding: const EdgeInsets.symmetric(vertical: 40), child: Column(children: [
                        IconDisc(switch (filter) { 'audio' => 'audioCat', 'favorites' => 'star', _ => 'images' }, size: 56, color: Palette.faint),
                        const SizedBox(height: 12),
                        Text(
                          _searching && _searchCtrl.text.trim().isNotEmpty
                              ? t.commonNothingFound
                              : switch (filter) { 'audio' => t.galleryNoAudio, 'favorites' => t.galleryNoStarred, _ => t.galleryNoPhotoVideo },
                          style: ts(14, weight: FontWeight.w500),
                        ),
                        Text(
                          _searching && _searchCtrl.text.trim().isNotEmpty
                              ? t.galleryTryAnotherQuery
                              : filter == 'favorites'
                                  ? t.galleryStarTip
                                  : t.gallerySearchingPlaces,
                          style: ts(12, color: Palette.faint),
                        ),
                      ])),
                    )
                  else if (filter == 'audio')
                    SliverList.builder(
                      itemCount: shown.length,
                      itemBuilder: (context, index) {
                        final m = shown[index];
                        final isSel = _selected.contains(m.file.id);
                        return Padding(
                          padding: const EdgeInsets.only(bottom: 6),
                          child: GestureDetector(
                            onLongPress: () => _toggleSelect(m),
                            child: Glass2(
                              depth: 1,
                              blur: false,
                              radius: 18,
                              tint: isSel ? Palette.accentWash : null,
                              child: GlassRow(
                                icon: 'audioCat',
                                title: m.file.name,
                                subtitle: '${LiveCore.size(m.bytes)} · ${m.place} · ${m.folder}',
                                tint: Palette.sand,
                                trailing: selecting ? RoundCheck(on: isSel) : null,
                                onTap: () => _open(m, shown),
                              ),
                            ),
                          ),
                        );
                      },
                    )
                  else
                    ..._gridSlivers(_cachedGroups, shown, columns),
                  SliverToBoxAdapter(child: SizedBox(height: widget.bottomInset + (selecting ? 92 : 14))),
                ],
              ),
              if (selecting)
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: widget.bottomInset + 8,
                  child: ActionBar(items: [
                    ('share', t.fileShare, () => showShareSheet(context, widget.core, widget.onNotice,
                        [for (final m in _selectedItems()) (m.file.placeId, m.file.path)])),
                    ('copy', t.galleryActionCopy, () => unawaited(_batchTransfer(move: false))),
                    ('move', t.galleryActionMove, () => unawaited(_batchTransfer(move: true))),
                    ('star', t.labelFavorites, () => unawaited(_batchFavourite())),
                    if (MediaTools.supported && filter != 'audio')
                      ('shield', t.galleryActionStripExif, () => unawaited(_batchStripMetadata())),
                    ('trash', t.commonDelete, () => unawaited(_batchDelete())),
                  ]),
                ),
            ]);
          },
        ),
      );
      final f = focused;
      if (!wide || f == null) return main;
      return Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Expanded(child: main),
        const SizedBox(width: 12),
        SizedBox(width: box.maxWidth >= 1000 ? 300 : 272, child: SingleChildScrollView(
          padding: EdgeInsets.only(bottom: widget.bottomInset),
          child: _Details(item: f, core: widget.core, onOpen: () => _open(f, [f]), onClose: () => setState(() => focused = null)),
        )),
      ]);
    });
  }

  List<Widget> _gridSlivers(List<(String, List<MediaFile>)> groups, List<MediaFile> shown, int columns) => [
        for (final (day, list) in groups) ...[
          SliverToBoxAdapter(child: SectionTitle(day, action: '${list.length}')),
          SliverGrid.builder(
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: columns,
              mainAxisSpacing: 6,
              crossAxisSpacing: 6,
            ),
            itemCount: list.length,
            itemBuilder: (context, index) {
              final m = list[index];
              final isSel = _selected.contains(m.file.id);
              return _Tile(
                key: ValueKey('${m.file.id}:${m.modifiedMs}'),
                item: m,
                core: widget.core,
                selected: isSel,
                selecting: _selected.isNotEmpty,
                onLongPress: () => _toggleSelect(m),
                onTap: () => _selected.isNotEmpty
                    ? _toggleSelect(m)
                    : (wide && m.photo && focused != m ? setState(() => focused = m) : _open(m, shown)),
              );
            },
          ),
        ],
      ];

  List<Widget> _albumSlivers(List<(String, List<MediaFile>)> albums, int columns) {
    if (albums.isEmpty) {
      return [
        SliverToBoxAdapter(child: Padding(padding: const EdgeInsets.all(30),
            child: Text(t.galleryNoAlbums, textAlign: TextAlign.center, style: ts(13, color: Palette.faint)))),
      ];
    }
    return [
      SliverGrid.builder(
        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: columns == 3 ? 2 : columns - 1,
          mainAxisSpacing: 10,
          crossAxisSpacing: 10,
          childAspectRatio: .86,
        ),
        itemCount: albums.length,
        itemBuilder: (context, index) {
          final (_, list) = albums[index];
          final cover = list.firstWhere((m) => m.photo, orElse: () => list.first);
          return Pressable(
            onTap: () => pushTool(context, _Album(name: list.first.folder, items: list, core: widget.core, open: _open)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Expanded(child: _Tile(key: ValueKey('alb:${cover.file.id}'), item: cover, core: widget.core, onTap: null, hero: false)),
              const SizedBox(height: 7),
              Text(list.first.folder, maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(13, weight: FontWeight.w600)),
              Text('${list.length} · ${list.first.place}', style: ts(11, color: Palette.faint)),
            ]),
          );
        },
      ),
    ];
  }
}

class _Icon extends StatelessWidget {
  const _Icon(this.icon, this.onTap, {this.active = false});
  final String icon;
  final VoidCallback onTap;
  final bool active;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(left: 6),
        child: Pressable(
          onTap: onTap,
          child: SizedBox(
            width: 38,
            height: 38,
            child: Glass2(
              depth: 1,
              radius: 13,
              tint: active ? Palette.accentWash : null,
              child: Center(child: RefIcon(icon, size: 17, color: active ? Palette.accent : Palette.text)),
            ),
          ),
        ),
      );
}

/// Virtualized media tile with cancellable LIFO thumbnail loading and optional multi-select badge.
class _Tile extends StatefulWidget {
  const _Tile({
    super.key,
    required this.item,
    required this.core,
    required this.onTap,
    this.onLongPress,
    this.hero = true,
    this.selected = false,
    this.selecting = false,
  });
  final MediaFile item;
  /// Off where the same file may show twice on one screen (an album's cover).
  final bool hero;
  final bool selected, selecting;
  final LiveCore core;
  final VoidCallback? onTap, onLongPress;

  @override
  State<_Tile> createState() => _TileState();
}

class _TileState extends State<_Tile> {
  ThumbHandle? _handle;
  Uint8List? _bytes;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant _Tile oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.item.file.id != widget.item.file.id || oldWidget.item.modifiedMs != widget.item.modifiedMs) {
      _handle?.cancel();
      _bytes = null;
      _failed = false;
      _load();
    }
  }

  ImageProvider? _localPhotoProvider() {
    final item = widget.item;
    if (!item.photo) return null;
    final path = widget.core.localPathSync(item.file.placeId, item.file.path);
    return path == null ? null : localFileImageProvider(path, maxSide: 320);
  }

  void _load() {
    final item = widget.item;
    if (_localPhotoProvider() != null) return;
    if (item.hasPhotoPreview) {
      final h = widget.core.requestMediaThumb(
        item,
        onData: (b) { if (mounted) setState(() { _bytes = b; _failed = false; }); },
        onError: () { if (mounted) setState(() => _failed = true); },
      );
      _handle = h;
      if (h.initial != null) _bytes = h.initial;
    } else if (item.video) {
      final h = widget.core.requestVideoCover(
        item,
        onData: (b) { if (mounted) setState(() { _bytes = b; _failed = false; }); },
        onError: () { if (mounted) setState(() => _failed = true); },
      );
      _handle = h;
      if (h.initial != null) _bytes = h.initial;
    }
  }

  @override
  void dispose() {
    _handle?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final item = widget.item;
    final bytes = _bytes;
    final localProv = _localPhotoProvider();
    final Widget picture;
    if (localProv != null) {
      final img = Image(
        image: localProv,
        fit: BoxFit.cover,
        gaplessPlayback: true,
        filterQuality: FilterQuality.medium,
        frameBuilder: (context, child, frame, sync) => (sync || frame != null)
            ? child
            : ColoredBox(color: Palette.text.withValues(alpha: .06)),
        errorBuilder: (_, _, _) => ColoredBox(
          color: Palette.text.withValues(alpha: .06),
          child: Center(child: RefIcon('images', size: 22, color: Palette.faint)),
        ),
      );
      picture = widget.hero ? Hero(tag: 'live-photo:${item.file.id}', flightShuttleBuilder: photoFlightShuttle, child: img) : img;
    } else if (item.hasPhotoPreview) {
      if (bytes != null) {
        final img = Image.memory(bytes, fit: BoxFit.cover, gaplessPlayback: true, cacheWidth: 320, filterQuality: FilterQuality.medium);
        picture = widget.hero ? Hero(tag: 'live-photo:${item.file.id}', flightShuttleBuilder: photoFlightShuttle, child: img) : img;
      } else {
        picture = ColoredBox(color: Palette.text.withValues(alpha: .06), child: _failed
            ? Center(child: RefIcon('images', size: 22, color: Palette.faint))
            : null);
      }
    } else if (item.photo) {
      picture = ColoredBox(color: Palette.text.withValues(alpha: .06), child: Center(
          child: Text(item.extension.toUpperCase(), style: ts(11, color: Palette.faint))));
    } else {
      picture = Stack(fit: StackFit.expand, children: [
        if (bytes != null)
          Image.memory(bytes, fit: BoxFit.cover, gaplessPlayback: true, cacheWidth: 440, filterQuality: FilterQuality.medium)
        else
          ColoredBox(color: Palette.text.withValues(alpha: .08)),
        Center(child: Container(width: 34, height: 34,
            decoration: const BoxDecoration(color: Color(0xAA000000), shape: BoxShape.circle),
            child: Center(child: RefIcon('play', size: 15, color: Palette.text)))),
        if (widget.core.durationOf(item) case final d?)
          Positioned(right: 6, bottom: 6, child: Container(padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              decoration: BoxDecoration(color: const Color(0xAA000000), borderRadius: BorderRadius.circular(6)),
              child: Text(playLength(d), style: ts(10.5, weight: FontWeight.w600, color: Colors.white)))),
      ]);
    }
    Widget content = Stack(fit: StackFit.expand, children: [
      picture,
      if (widget.selected)
        Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: Palette.accent, width: 2.5),
            color: Palette.accent.withValues(alpha: .16),
          ),
        ),
      if (widget.selecting)
        Positioned(top: 6, right: 6, child: RoundCheck(on: widget.selected)),
    ]);
    final tile = RepaintBoundary(child: ClipRRect(borderRadius: BorderRadius.circular(14), child: SizedBox.expand(child: content)));
    final body = widget.onTap == null ? tile : Pressable(onTap: widget.onTap!, child: tile);
    return widget.onLongPress == null ? body : GestureDetector(onLongPress: widget.onLongPress, child: body);
  }
}

/// One folder's photos and videos (virtualized GridView.builder).
class _Album extends StatelessWidget {
  const _Album({required this.name, required this.items, required this.core, required this.open});
  final String name;
  final List<MediaFile> items;
  final LiveCore core;
  final void Function(MediaFile, List<MediaFile>) open;

  @override
  Widget build(BuildContext context) => ToolScaffold(
        title: name,
        subtitle: t.filesItemsCount(items.length),
        scroll: false,
        body: LayoutBuilder(builder: (context, box) => GridView.builder(
          padding: EdgeInsets.only(bottom: MediaQuery.paddingOf(context).bottom + 24),
          scrollCacheExtent: const ScrollCacheExtent.pixels(360),
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: box.maxWidth >= 700 ? 5 : Prefs.get<int>('media.columns'),
            mainAxisSpacing: 6,
            crossAxisSpacing: 6,
          ),
          itemCount: items.length,
          itemBuilder: (context, index) {
            final m = items[index];
            return _Tile(key: ValueKey('a:${m.file.id}:${m.modifiedMs}'), item: m, core: core, onTap: () => open(m, items));
          },
        )),
      );
}

/// The side panel of a wide screen: the photo larger, where it is, and what can be done with it.
class _Details extends StatelessWidget {
  const _Details({required this.item, required this.core, required this.onOpen, required this.onClose});
  final MediaFile item;
  final LiveCore core;
  final VoidCallback onOpen, onClose;

  @override
  Widget build(BuildContext context) {
    final localPath = core.localPathSync(item.file.placeId, item.file.path);
    final localProv = localPath == null ? null : localFileImageProvider(localPath, maxSide: 600);
    return Glass2(radius: 26, padding: const EdgeInsets.all(12), child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      AspectRatio(aspectRatio: 4 / 3, child: ClipRRect(borderRadius: BorderRadius.circular(18), child: localProv != null
          ? Image(image: localProv, fit: BoxFit.cover, width: double.infinity, gaplessPlayback: true,
              errorBuilder: (_, _, _) => ColoredBox(color: Palette.text.withValues(alpha: .06), child: Center(child: RefIcon('images', size: 28, color: Palette.faint))))
          : FutureBuilder<Uint8List>(
              future: item.file.imagePng(600), builder: (context, snap) => snap.hasData
                  ? Image.memory(snap.data!, fit: BoxFit.cover, width: double.infinity, gaplessPlayback: true)
                  : ColoredBox(color: Palette.text.withValues(alpha: .06))))),
      const SizedBox(height: 10),
      Text(item.file.name, maxLines: 2, overflow: TextOverflow.ellipsis, style: ts(15, weight: FontWeight.w600)),
      Text('${item.bytes < 1 << 20 ? t.sizeKb((item.bytes / 1024).ceil()) : t.sizeMb((item.bytes / (1 << 20)).toStringAsFixed(1).replaceAll('.', ','))} · ${item.place}',
          style: ts(11.5, color: Palette.faint)),
      const SizedBox(height: 10),
      Row(children: [
        Expanded(child: GhostButton(label: t.fileOpen, icon: 'eye', onTap: onOpen)),
        const SizedBox(width: 6),
        Expanded(child: GhostButton(label: t.fileMore, icon: 'more', onTap: () => placeFileActions(context, item.file, onDeleted: onClose))),
      ]),
      const SizedBox(height: 12),
      for (final (k, v) in [(t.filesPropType, item.extension.toUpperCase()), (t.commonFolder, item.folder), (t.filesPlaceTitle, item.place)])
        Padding(padding: const EdgeInsets.symmetric(vertical: 3), child: Row(children: [
          Expanded(child: Text(k, style: ts(11.5, color: Palette.faint))),
          Flexible(child: Text(v, maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(11.5, weight: FontWeight.w500))),
        ])),
      const SizedBox(height: 6),
      GhostButton(label: t.commonClose, icon: 'x', onTap: onClose),
    ]));
  }
}
