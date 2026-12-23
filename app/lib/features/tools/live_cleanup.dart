import 'package:paranoic/features/files/delete_flow.dart';
import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'package:paranoic/core/live_core.dart';
import 'package:paranoic/design/controls.dart';
import 'package:paranoic/design/file_badge.dart';
import 'package:paranoic/design/glass2.dart';
import 'package:paranoic/design/haptics.dart';
import 'package:paranoic/design/icons.dart';
import 'package:paranoic/design/notice.dart';
import 'package:paranoic/design/theme.dart';
import 'package:paranoic/design/tool_page.dart';
import 'package:paranoic/features/home/storage_meter.dart' show triggerStorageBurn;
import 'package:paranoic/features/viewers/archive_viewer.dart' show RoundCheck;
import 'package:paranoic/services/core_services.dart';
import 'package:paranoic/services/media_tools.dart';
import 'package:paranoic/platform/device.dart';
import 'package:paranoic/design/l10n.dart';

/// Immutable scan result bound strictly to its source `(placeId, generation)`.
/// A report produced for one drive can never be rendered or deleted against another drive.
class CleanupSnapshot {
  const CleanupSnapshot({
    required this.placeId,
    required this.generation,
    required this.deep,
    this.hygiene,
    this.fallback,
  });

  final String placeId;
  final int generation;
  final bool deep;
  final HygieneReport? hygiene;
  final CleanupReport? fallback;

  bool get partial => hygiene?.partial ?? fallback?.partial ?? false;
}

/// Smart Storage Analyzer & Private Hygiene:
/// - On Android shared storage: fast single-pass MediaStore + bounded 2-stage SHA-256 duplicates + EXIF/GPS audit
/// - On Desktop / SAF / fallback: Rust Core's `cleanupScan` (Quick or Deep)
/// - Duplicate deletion always re-verifies BOTH keeper and target in Rust immediately before removal
/// - Zero automatic silent deletions: every removal is explicitly confirmed and distinguishes Trash vs Freed space.
class LiveCleanup extends StatefulWidget {
  const LiveCleanup({super.key, required this.core, required this.notice});
  final LiveCore core;
  final ValueChanged<String> notice;

  @override
  State<LiveCleanup> createState() => _LiveCleanupState();
}

class _LiveCleanupState extends State<LiveCleanup> {
  late String _place = (widget.core.readablePlaces.where((p) => p.removable && p.writable).firstOrNull
      ?? widget.core.readablePlaces.firstOrNull)?.id ?? widget.core.here.$1;

  String _section = 'overview'; // overview | gps | duplicates | large | apks | screenshots | downloads | apps
  int _visibleLimit = 40;
  bool _loading = true;
  bool _busy = false;
  bool _deepMode = false;
  String? _busyText;

  int _generation = 0;
  CleanupSnapshot? _snapshot;
  final _selection = <String, HygieneFileItem>{};
  final _removedPaths = <String>{};

  int get _selectedBytes => _selection.values.fold(0, (sum, e) => sum + e.bytes);

  bool _isSnapshotValid(CleanupSnapshot? snap) =>
      snap != null && snap.placeId == _place && snap.generation == _generation;

  @override
  void initState() {
    super.initState();
    unawaited(_scan(deep: false));
  }

  @override
  void dispose() {
    _generation++;
    unawaited(Device.current.mediaLibrary?.hygieneScanCancel());
    super.dispose();
  }

  void _cancelActiveScan() {
    _generation++;
    unawaited(Device.current.mediaLibrary?.hygieneScanCancel());
    if (mounted) {
      setState(() => _loading = false);
    }
  }

  Future<void> _scan({bool? deep}) async {
    final runDeep = deep ?? _deepMode;
    final scanPlace = _place;
    final scanGen = ++_generation;
    unawaited(Device.current.mediaLibrary?.hygieneScanCancel());
    setState(() {
      _deepMode = runDeep;
      _loading = true;
      _snapshot = null; // Immediately drop any previous drive's report!
      _selection.clear();
      _removedPaths.clear();
    });
    final library = Device.current.mediaLibrary;
    final partialMode = widget.core.partialStorageAccess;
    try {
      if (library != null && !partialMode) {
        final root = widget.core.localPathSync(scanPlace, '') ?? await widget.core.services.placeRoot(scanPlace);
        if (!mounted || scanGen != _generation || scanPlace != _place) return;
        HygieneReport? report;
        if (root != null && root.isNotEmpty) {
          report = await library.hygieneScan(root, deep: runDeep);
        }
        if (!mounted || scanGen != _generation || scanPlace != _place) return;
        if (report != null) {
          setState(() {
            _snapshot = CleanupSnapshot(
              placeId: scanPlace,
              generation: scanGen,
              deep: report!.deep,
              hygiene: report,
            );
            _loading = false;
          });
          return;
        }
      }
      final coreReport = await widget.core.services.cleanupScan(scanPlace, deep: runDeep);
      if (!mounted || scanGen != _generation || scanPlace != _place) return;
      setState(() {
        _snapshot = CleanupSnapshot(
          placeId: scanPlace,
          generation: scanGen,
          deep: coreReport.deep,
          fallback: coreReport,
        );
        _loading = false;
      });
    } catch (e, st) {
      if (!mounted || scanGen != _generation || scanPlace != _place) return;
      setState(() {
        _snapshot = null;
        _loading = false;
      });
      notifyError(
        layer: 'storage',
        code: 'HYGIENE_SCAN_FAIL',
        summary: t.cleanupAnalysisFailed,
        error: e,
        stack: st,
      );
    }
  }

  void _pickPlace() => showGlassSheet<void>(
        context,
        title: t.cleanupWhereTitle,
        body: (sheet) => GlassList(children: [
          for (final p in widget.core.readablePlaces)
            GlassRow(
              icon: p.id == _place ? 'check' : 'drive',
              title: widget.core.placeTitleById(p.id) ?? p.name,
              tint: p.id == _place ? Palette.accent : null,
              onTap: () {
                Navigator.of(sheet).pop();
                if (_place != p.id) {
                  setState(() {
                    _place = p.id;
                    _section = 'overview';
                    _visibleLimit = 40;
                    _snapshot = null;
                    _selection.clear();
                    _removedPaths.clear();
                  });
                  unawaited(_scan(deep: _deepMode));
                }
              },
            ),
        ]),
      );

  List<HygieneFileItem> _liveList(List<HygieneFileItem> src) =>
      [for (final i in src) if (!_removedPaths.contains(i.path)) i];

  /// Deterministic canonical order: oldest modifiedMs first (index 0 = keeper), tie-break by path.
  List<HygieneFileItem> _sortedDupGroup(List<HygieneFileItem> group) => [...group]
    ..sort((a, b) {
      final cmp = a.modifiedMs.compareTo(b.modifiedMs);
      return cmp != 0 ? cmp : a.path.compareTo(b.path);
    });

  List<List<HygieneFileItem>> _liveDups(List<List<HygieneFileItem>> src) => [
        for (final g in src)
          if (_liveList(g) case final alive when alive.length >= 2) _sortedDupGroup(alive),
      ];

  /// Live duplicate groups for the active snapshot (both Android hygiene and Rust fallback).
  List<List<HygieneFileItem>> _activeDuplicateGroups(CleanupSnapshot snap) {
    if (snap.hygiene case final h?) {
      return _liveDups(h.duplicates);
    }
    if (snap.fallback case final f?) {
      final groups = <List<HygieneFileItem>>[];
      for (var i = 0; i < f.duplicates.length; i++) {
        final hash = i < f.duplicateHashes.length ? f.duplicateHashes[i] : '';
        groups.add([
          for (final e in f.duplicates[i])
            HygieneFileItem(
              path: e.path,
              name: e.name,
              bytes: e.bytes,
              modifiedMs: e.modifiedMs ?? 0,
              hash: hash,
              hashKind: hash.isNotEmpty ? 'blake3' : '',
            ),
        ]);
      }
      return _liveDups(groups);
    }
    return const [];
  }

  /// Ensures selecting [item] can never leave EVERY copy of a duplicate group selected.
  void _toggle(HygieneFileItem item, {List<HygieneFileItem>? dupGroup}) {
    if (_busy) return;
    Haptics.tap();
    if (_selection.containsKey(item.path)) {
      setState(() => _selection.remove(item.path));
      return;
    }
    if (dupGroup != null && dupGroup.length >= 2) {
      final unselectedOthers = dupGroup.where((e) => e.path != item.path && !_selection.containsKey(e.path)).length;
      if (unselectedOthers == 0) {
        widget.notice(t.cleanupKeepOneCopyNotice);
        return;
      }
    }
    setState(() => _selection[item.path] = item);
  }

  void _chooseAll(List<HygieneFileItem> list, bool on) => setState(() {
        for (final e in list) {
          on ? _selection[e.path] = e : _selection.remove(e.path);
        }
      });

  /// ALWAYS removes the keeper from `_selection` before selecting copies.
  void _chooseDuplicateCopies(List<List<HygieneFileItem>> groups) => setState(() {
        for (final g in groups) {
          final sorted = _sortedDupGroup(g);
          if (sorted.length < 2) continue;
          final keeper = sorted.first;
          _selection.remove(keeper.path);
          for (final e in sorted.skip(1)) {
            _selection[e.path] = e;
          }
        }
      });

  /// Rules:
  /// - Refuses deletion unless `_snapshot` matches active `_place` and `_generation`.
  /// - Routes duplicate files through Rust `cleanupDeleteVerifiedDuplicates` (re-verifying keeper + target).
  /// - Reports Trash vs Freed bytes honestly without claiming space was freed when moved to `.pfm-trash`.
  Future<void> _deleteSelected() async {
    final snap = _snapshot;
    if (_busy || _selection.isEmpty || !_isSnapshotValid(snap)) return;
    final place = snap!.placeId;
    final selectedMap = Map<String, HygieneFileItem>.of(_selection);
    final selectedList = selectedMap.values.toList();

    // Classify selected items: verified duplicates (with an unselected keeper) vs ordinary files.
    final dupGroups = _activeDuplicateGroups(snap);
    final dupCandidates = <DuplicateDeleteCandidateInfo>[];
    final dupTargetPaths = <String>{};

    for (final group in dupGroups) {
      final chosenInGroup = [for (final item in group) if (selectedMap.containsKey(item.path)) item];
      if (chosenInGroup.isEmpty) continue;
      final unselected = [for (final item in group) if (!selectedMap.containsKey(item.path)) item];
      if (unselected.isEmpty) {
        // Hard client-side guard (2.3): refuse if all copies of a group are somehow selected.
        widget.notice(t.cleanupKeepOneCopyNotice);
        return;
      }
      final keeper = unselected.first;
      for (final target in chosenInGroup) {
        if (target.hash.isNotEmpty && target.hashKind.isNotEmpty && !dupTargetPaths.contains(target.path)) {
          dupTargetPaths.add(target.path);
          dupCandidates.add(DuplicateDeleteCandidateInfo(
            placeId: place,
            targetPath: target.path,
            keeperPath: keeper.path,
            expectedSize: target.bytes,
            expectedHash: target.hash,
            hashKind: target.hashKind,
          ));
        }
      }
    }

    final plainItems = [
      for (final f in selectedList)
        if (!dupTargetPaths.contains(f.path)) f,
    ];

    setState(() {
      _busy = true;
      _busyText = dupCandidates.isNotEmpty ? t.cleanupVerifyingDuplicates : null;
    });

    try {
      final decision = await confirmPlaceDeletionMode(
        context,
        widget.core,
        place,
        [for (final f in selectedList) f.name],
      );
      if (decision == null || !mounted || !_isSnapshotValid(_snapshot)) return;
      final permanent = decision.permanent;

      var trashedCount = 0;
      var trashedBytes = 0;
      var deletedCount = 0;
      var freedBytes = 0;
      var skippedChanged = 0;
      final removed = <String>{};

      if (dupCandidates.isNotEmpty) {
        final dupRes = await widget.core.services.cleanupDeleteVerifiedDuplicates(
          dupCandidates,
          permanent: permanent,
        );
        for (final p in dupRes.trashedPaths) {
          removed.add(p);
          trashedCount++;
        }
        trashedBytes += dupRes.trashedBytes;
        for (final p in dupRes.deletedPermanentlyPaths) {
          removed.add(p);
          deletedCount++;
        }
        freedBytes += dupRes.freedBytes;
        skippedChanged += dupRes.skippedChangedPaths.length;

        if (dupRes.trashedPaths.isNotEmpty || dupRes.deletedPermanentlyPaths.isNotEmpty) {
          final allDone = [...dupRes.trashedPaths, ...dupRes.deletedPermanentlyPaths];
          widget.core.evictMediaByIds({for (final p in allDone) '$place/$p'});
          unawaited(widget.core.notifyMediaRemoved([for (final p in allDone) (place, p)]));
          widget.core.invalidateListings();
          if (dupRes.trashedPaths.isNotEmpty) {
            unawaited(widget.core.refreshTrashCount());
          }
          triggerStorageBurn();
        }
        if (dupRes.failedPaths.isNotEmpty) {
          throw DeleteFailure(dupRes.failedPaths.length, dupCandidates.length, t.filesDeleteIncomplete);
        }
      }

      if (plainItems.isNotEmpty) {
        final plainRes = await executeDeleteItems(
          widget.core,
          [for (final f in plainItems) (place: place, path: f.path, folder: false)],
          permanent: permanent,
        );
        final plainBytes = plainItems.fold<int>(0, (s, e) => s + e.bytes);
        if (plainRes.trashedCount > 0) {
          trashedCount += plainRes.trashedCount;
          trashedBytes += plainBytes;
        }
        if (plainRes.deletedCount > 0) {
          deletedCount += plainRes.deletedCount;
          freedBytes += plainBytes;
        }
        for (final f in plainItems) {
          removed.add(f.path);
        }
      }

      if (!mounted || !_isSnapshotValid(_snapshot)) return;
      setState(() {
        for (final p in removed) {
          _selection.remove(p);
          _removedPaths.add(p);
        }
        // Also deselect any skipped-changed duplicates so the user re-checks them.
        if (skippedChanged > 0) {
          for (final c in dupCandidates) {
            if (!removed.contains(c.targetPath)) {
              _selection.remove(c.targetPath);
            }
          }
        }
      });

      if (skippedChanged > 0) {
        widget.notice(t.cleanupDupsSkippedChanged(skippedChanged));
      } else if (trashedCount > 0 && deletedCount == 0) {
        Haptics.success();
        widget.notice(t.cleanupMovedToTrashSummary(trashedCount, LiveCore.size(trashedBytes)));
      } else if (deletedCount > 0 && trashedCount == 0) {
        Haptics.success();
        widget.notice(t.cleanupFreedSummary(deletedCount, LiveCore.size(freedBytes)));
      } else if (trashedCount > 0 || deletedCount > 0) {
        Haptics.success();
        widget.notice(
          '${t.cleanupMovedToTrashSummary(trashedCount, LiveCore.size(trashedBytes))} · '
          '${t.cleanupFreedSummary(deletedCount, LiveCore.size(freedBytes))}',
        );
      }
    } catch (e, st) {
      notifyError(layer: 'storage', code: 'HYGIENE_DELETE_FAIL', summary: t.filesDeleteIncomplete, error: e, stack: st);
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _busyText = null;
        });
      }
    }
  }

  Future<void> _stripGpsSelected() async {
    final snap = _snapshot;
    if (_busy || _selection.isEmpty || !MediaTools.supported || !_isSnapshotValid(snap)) return;
    final place = snap!.placeId;
    final files = _selection.values.toList();
    setState(() {
      _busy = true;
      _busyText = t.cleanupGpsStart(files.length);
    });
    var ok = 0;
    Object? firstErr;
    StackTrace? firstSt;
    for (var i = 0; i < files.length; i++) {
      if (!_isSnapshotValid(_snapshot)) break;
      final f = files[i];
      try {
        await MediaTools.stripPhotoMetadata(widget.core.services, place, f.path);
        ok++;
        _selection.remove(f.path);
      } catch (e, st) {
        firstErr ??= e;
        firstSt ??= st;
      }
      if (mounted) {
        setState(() => _busyText = t.galleryCleanProgress(i + 1, files.length));
      }
    }
    unawaited(widget.core.refreshMedia());
    if (!mounted) return;
    setState(() {
      _busy = false;
      _busyText = null;
    });
    if (firstErr != null) {
      notifyError(
        layer: 'media',
        code: 'HYGIENE_EXIF_FAIL',
        summary: t.cleanupGpsPartial(ok, files.length),
        error: firstErr,
        stack: firstSt,
      );
    } else {
      Haptics.success();
      widget.notice(t.cleanupGpsDone(ok));
    }
  }

  Widget _fileRow(
    HygieneFileItem item, {
    String? badge,
    bool isKeeper = false,
    List<HygieneFileItem>? dupGroup,
  }) {
    final folder = item.path.contains('/') ? item.path.substring(0, item.path.lastIndexOf('/')) : t.cleanupInRoot;
    final sub = [
      LiveCore.size(item.bytes),
      folder,
      if (isKeeper) t.cleanupKeeperBadge,
      if (badge != null && badge.isNotEmpty) badge,
    ].join(' · ');
    return GlassRow(
      icon: isKeeper ? 'shield' : fileCategoryIconName(item.name),
      tint: isKeeper ? Palette.green : null,
      title: item.name,
      subtitle: sub,
      trailing: RoundCheck(on: _selection.containsKey(item.path)),
      onTap: _busy ? null : () => _toggle(item, dupGroup: dupGroup),
    );
  }

  Widget _modeBar() => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Row(children: [
          GlassChip(
            label: t.cleanupModeQuick,
            selected: !_deepMode,
            onTap: _busy ? () {} : () { if (_deepMode || !_loading) unawaited(_scan(deep: false)); },
          ),
          const SizedBox(width: 8),
          GlassChip(
            label: t.cleanupModeDeep,
            selected: _deepMode,
            onTap: _busy ? () {} : () { if (!_deepMode || !_loading) unawaited(_scan(deep: true)); },
          ),
        ]),
      );

  Widget _partialBanner(CleanupSnapshot snap) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Glass2(
          depth: 1,
          radius: 16,
          tint: Palette.sand.withValues(alpha: .10),
          padding: const EdgeInsets.all(12),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(t.cleanupPartialBannerTitle, style: ts(13, weight: FontWeight.w700, color: Palette.sand)),
            const SizedBox(height: 3),
            Text(t.cleanupPartialBannerBody, style: ts(12, color: Palette.faint)),
            if (!snap.deep && !_busy && !_loading) ...[
              const SizedBox(height: 8),
              GhostButton(
                label: t.cleanupRunDeepAction,
                icon: 'search',
                onTap: () => unawaited(_scan(deep: true)),
              ),
            ],
          ]),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final snap = _isSnapshotValid(_snapshot) ? _snapshot : null;
    final hygiene = snap?.hygiene;
    final fallback = snap?.fallback;
    final hasGpsSelected = _section == 'gps' && _selection.isNotEmpty && MediaTools.supported;

    return ToolScaffold(
      title: t.cleanupTitle,
      subtitle: _busyText ?? (widget.core.placeTitleById(_place) ?? t.vaultFallbackName),
      actions: [
        ToolButton(icon: 'drive', onTap: () { if (!_busy) _pickPlace(); }),
        ToolButton(icon: 'refresh', onTap: () { if (!_busy && !_loading) unawaited(_scan(deep: _deepMode)); }),
      ],
      bottom: _selection.isEmpty || snap == null
          ? null
          : ActionBar(items: [
              ('x', t.cleanupClearSelection(_selection.length), () => setState(_selection.clear)),
              if (hasGpsSelected)
                ('shield', _busy ? t.cleanupCleaning : t.cleanupGpsCopiesAction, () => unawaited(_stripGpsSelected())),
              ('trash', _busy ? t.cleanupDeleting : t.cleanupDeleteSize(LiveCore.size(_selectedBytes)), () => unawaited(_deleteSelected())),
            ]),
      body: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        _modeBar(),
        if (widget.core.partialStorageAccess)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Glass2(
              depth: 1,
              radius: 16,
              padding: const EdgeInsets.all(12),
              child: Text(t.safPartialCleanupNote, style: ts(12, color: Palette.sand)),
            ),
          ),
        if (_loading)
          Column(children: [
            const SizedBox(height: 32),
            const CircularProgressIndicator(),
            const SizedBox(height: 14),
            Text(t.cleanupScanning, style: ts(13, color: Palette.faint)),
            const SizedBox(height: 14),
            GhostButton(label: t.cleanupCancelScan, icon: 'x', onTap: _cancelActiveScan),
          ])
        else if (snap != null && hygiene != null) ...[
          if (snap.partial) _partialBanner(snap),
          _buildAndroidHygiene(hygiene),
        ] else if (snap != null && fallback != null) ...[
          if (snap.partial) _partialBanner(snap),
          _buildFallback(fallback),
        ] else
          EmptyState(
            icon: 'storageclean',
            title: t.cleanupUnavailableTitle,
            remark: t.cleanupUnavailableSub,
          ),
      ]),
    );
  }

  Widget _buildAndroidHygiene(HygieneReport report) {
    final dups = _liveDups(report.duplicates);
    final large = _liveList(report.largeFiles);
    final apks = _liveList(report.apks);
    final shots = _liveList(report.screenshots);
    final oldDl = _liveList(report.oldDownloads);
    final junk = _liveList(report.junkFiles);
    final gps = _liveList(report.gpsPhotos);
    final dlAndJunk = [...junk, ...oldDl];

    final dupExtraBytes = dups.fold<int>(0, (s, g) => s + g.skip(1).fold<int>(0, (a, e) => a + e.bytes));
    final apkBytes = apks.fold<int>(0, (s, e) => s + e.bytes);
    final shotsBytes = shots.fold<int>(0, (s, e) => s + e.bytes);
    final dlJunkBytes = dlAndJunk.fold<int>(0, (s, e) => s + e.bytes);
    final largeBytes = large.fold<int>(0, (s, e) => s + e.bytes);

    // Deduplicate reclaimable bytes across overlapping categories by unique path.
    final uniqueReclaimable = <String, int>{};
    for (final g in dups) {
      for (final copy in g.skip(1)) {
        uniqueReclaimable.putIfAbsent(copy.path, () => copy.bytes);
      }
    }
    for (final e in apks) {
      uniqueReclaimable.putIfAbsent(e.path, () => e.bytes);
    }
    for (final e in dlAndJunk) {
      uniqueReclaimable.putIfAbsent(e.path, () => e.bytes);
    }
    final reclaimable = uniqueReclaimable.values.fold<int>(0, (s, b) => s + b);

    final tabs = <(String id, String label)>[
      ('overview', t.cleanupTabOverview),
      ('gps', 'GPS / EXIF (${gps.length})'),
      ('duplicates', t.cleanupTabDuplicates(dups.length)),
      ('large', t.cleanupTabLarge(large.length)),
      ('apks', 'APK (${apks.length})'),
      ('screenshots', t.cleanupTabScreenshots(shots.length)),
      ('downloads', t.cleanupTabDownloads(dlAndJunk.length)),
    ];

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      // 1. What can be freed
      Glass2(
        depth: 1,
        radius: 22,
        padding: const EdgeInsets.all(14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Container(
              width: 52,
              height: 52,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: Palette.accent.withValues(alpha: .16),
                border: Border.all(color: Palette.accent.withValues(alpha: .55), width: 2),
              ),
              child: Center(child: RefIcon('broom', size: 24, color: Palette.accent)),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(
                  reclaimable == 0 ? t.cleanupNothing : t.cleanupCanFree(LiveCore.size(reclaimable)),
                  style: ts(14.5, weight: FontWeight.w700),
                ),
                const SizedBox(height: 2),
                Text(
                  t.cleanupScanStats(report.scannedCount, report.scanMs),
                  style: ts(10.5, color: Palette.faint),
                ),
              ]),
            ),
          ]),
        ]),
      ),
      const SizedBox(height: 10),

      // 2. Category Chips
      SizedBox(
        height: 36,
        child: ListView(
          scrollDirection: Axis.horizontal,
          children: [
            for (final (id, label) in tabs)
              Padding(
                padding: const EdgeInsets.only(right: 6),
                child: GlassChip(
                  label: label,
                  selected: _section == id,
                  onTap: () => setState(() {
                    _section = id;
                    _visibleLimit = 40;
                    _selection.clear();
                  }),
                ),
              ),
          ],
        ),
      ),
      const SizedBox(height: 10),

      // 3. Active Section Body
      if (_section == 'overview') ...[
        SectionTitle(t.cleanupPrivacySection),
        GlassList(children: [
          GlassRow(
            icon: 'globe',
            tint: gps.isEmpty ? Palette.green : Palette.sand,
            title: t.cleanupGpsPhotosTitle,
            subtitle: gps.isEmpty ? t.cleanupGpsNoneSub : t.cleanupGpsFoundSub(gps.length),
            onTap: () => setState(() { _section = 'gps'; _visibleLimit = 40; }),
          ),
          GlassRow(
            icon: 'images',
            tint: Palette.blue,
            title: t.cleanupScreenshotsTitle,
            subtitle: shots.isEmpty ? t.cleanupScreenshotsNone : t.cleanupScreenshotsSub(shots.length, LiveCore.size(shotsBytes)),
            onTap: () => setState(() { _section = 'screenshots'; _visibleLimit = 40; }),
          ),
        ]),
        SectionTitle(t.cleanupMemorySection),
        GlassList(children: [
          GlassRow(
            icon: 'copy',
            tint: dups.isEmpty ? Palette.green : Palette.accent,
            title: t.cleanupDupsTitle,
            subtitle: dups.isEmpty ? t.cleanupDupsNone : t.cleanupDupsFoundSub(dups.length, LiveCore.size(dupExtraBytes)),
            onTap: () => setState(() { _section = 'duplicates'; _visibleLimit = 40; }),
          ),
          GlassRow(
            icon: 'storageclean',
            tint: Palette.blue,
            title: t.cleanupLargeTitle,
            subtitle: large.isEmpty ? t.cleanupLargeNone : t.cleanupItemsAndSize(large.length, LiveCore.size(largeBytes)),
            onTap: () => setState(() { _section = 'large'; _visibleLimit = 40; }),
          ),
          GlassRow(
            icon: 'downloadCat',
            tint: Palette.green,
            title: t.cleanupApksTitle,
            subtitle: apks.isEmpty ? t.cleanupApksNone : t.cleanupFilesAndSize(apks.length, LiveCore.size(apkBytes)),
            onTap: () => setState(() { _section = 'apks'; _visibleLimit = 40; }),
          ),
          GlassRow(
            icon: 'folder',
            tint: Palette.sand,
            title: t.cleanupOldDownloadsTitle,
            subtitle: dlAndJunk.isEmpty ? t.cleanupCleanShort : t.cleanupFilesAndSize(dlAndJunk.length, LiveCore.size(dlJunkBytes)),
            onTap: () => setState(() { _section = 'downloads'; _visibleLimit = 40; }),
          ),
        ]),
        const SizedBox(height: 8),
        Text(
          t.cleanupSafetyNote,
          textAlign: TextAlign.center,
          style: ts(11.5, color: Palette.faint),
        ),
      ] else if (_section == 'gps') ...[
        SectionTitle(
          t.cleanupGpsHeader(gps.length),
          action: gps.isEmpty ? null : (gps.every((e) => _selection.containsKey(e.path)) ? t.commonUnselectAll : t.commonSelectAll),
          onAction: gps.isEmpty ? null : () => _chooseAll(gps, !gps.every((e) => _selection.containsKey(e.path))),
        ),
        if (gps.isEmpty)
          EmptyState(icon: 'shield', title: t.cleanupGpsEmptyTitle, remark: t.cleanupGpsEmptySub)
        else ...[
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(
              t.cleanupGpsTip,
              style: ts(12, color: Palette.faint),
            ),
          ),
          GlassList(children: [
            for (final item in gps.take(_visibleLimit)) _fileRow(item, badge: item.extra.isNotEmpty ? 'GPS · ${item.extra}' : 'GPS'),
          ]),
          if (gps.length > _visibleLimit) ...[
            const SizedBox(height: 8),
            GhostButton(
              label: t.cleanupShowMore(gps.length - _visibleLimit),
              onTap: () => setState(() => _visibleLimit += 60),
            ),
          ],
        ],
      ] else if (_section == 'duplicates') ...[
        SectionTitle(
          t.cleanupDupsHeader(dups.length),
          action: dups.isEmpty ? null : t.cleanupSelectDuplicates,
          onAction: dups.isEmpty ? null : () => _chooseDuplicateCopies(dups),
        ),
        if (dups.isEmpty)
          EmptyState(icon: 'check', title: t.cleanupDupsEmptyTitle, remark: t.cleanupDupsEmptySub)
        else ...[
          for (final (idx, group) in dups.take(_visibleLimit ~/ 2).indexed) ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 6, 4, 4),
              child: Text(t.cleanupDupGroupHeader(idx + 1, group.length, LiveCore.size(group.first.bytes)),
                  style: ts(11.5, color: Palette.faint)),
            ),
            GlassList(children: [
              for (final (itemIdx, item) in group.indexed)
                _fileRow(item, isKeeper: itemIdx == 0, dupGroup: group),
            ]),
          ],
          if (dups.length > _visibleLimit ~/ 2) ...[
            const SizedBox(height: 8),
            GhostButton(
              label: t.cleanupShowMore(dups.length - _visibleLimit ~/ 2),
              onTap: () => setState(() => _visibleLimit += 40),
            ),
          ],
        ],
      ] else if (_section == 'large') ...[
        _simpleCategory(t.cleanupLargeTitle, large, t.cleanupLargeNone, t.cleanupLargeEmptySub),
      ] else if (_section == 'apks') ...[
        _simpleCategory(t.cleanupApksTitle, apks, t.cleanupApksEmptyTitle, t.cleanupApksEmptySub),
      ] else if (_section == 'screenshots') ...[
        _simpleCategory(t.cleanupScreenshotsTitle, shots, t.cleanupScreenshotsNone, t.cleanupScreenshotsEmptySub),
      ] else if (_section == 'downloads') ...[
        _simpleCategory(t.cleanupOldDownloadsTitle, dlAndJunk, t.cleanupDownloadsEmptyTitle, t.cleanupDownloadsEmptySub),
      ],
    ]);
  }

  Widget _simpleCategory(String title, List<HygieneFileItem> list, String emptyTitle, String emptyRemark) {
    final allOn = list.isNotEmpty && list.every((e) => _selection.containsKey(e.path));
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      SectionTitle(
        '$title (${list.length})',
        action: list.isEmpty ? null : (allOn ? t.commonUnselectAll : t.commonSelectAll),
        onAction: list.isEmpty ? null : () => _chooseAll(list, !allOn),
      ),
      if (list.isEmpty)
        EmptyState(icon: 'check', title: emptyTitle, remark: emptyRemark)
      else ...[
        GlassList(children: [for (final item in list.take(_visibleLimit)) _fileRow(item)]),
        if (list.length > _visibleLimit) ...[
          const SizedBox(height: 8),
          GhostButton(
            label: t.cleanupShowMore(list.length - _visibleLimit),
            onTap: () => setState(() => _visibleLimit += 60),
          ),
        ],
      ],
    ]);
  }

  Widget _buildFallback(CleanupReport report) {
    final dups = <List<HygieneFileItem>>[];
    for (var i = 0; i < report.duplicates.length; i++) {
      final hash = i < report.duplicateHashes.length ? report.duplicateHashes[i] : '';
      dups.add([
        for (final e in report.duplicates[i])
          HygieneFileItem(
            path: e.path,
            name: e.name,
            bytes: e.bytes,
            modifiedMs: e.modifiedMs ?? 0,
            hash: hash,
            hashKind: hash.isNotEmpty ? 'blake3' : '',
          ),
      ]);
    }
    final large = [
      for (final e in report.largeFiles) HygieneFileItem(path: e.path, name: e.name, bytes: e.bytes, modifiedMs: e.modifiedMs ?? 0),
    ];
    final aliveDups = _liveDups(dups);
    final aliveLarge = _liveList(large);
    final uniqueCopies = <String, int>{};
    for (final g in aliveDups) {
      for (final copy in g.skip(1)) {
        uniqueCopies.putIfAbsent(copy.path, () => copy.bytes);
      }
    }
    final copies = uniqueCopies.values.fold<int>(0, (s, b) => s + b);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      GlassList(children: [
        GlassRow(
          icon: 'copy',
          title: t.cleanupFallbackDupsTitle,
          subtitle: aliveDups.isEmpty ? t.cleanupFallbackNone : t.cleanupDupsFoundSub(aliveDups.length, LiveCore.size(copies)),
          trailing: const SizedBox(),
        ),
        GlassRow(
          icon: 'storageclean',
          title: t.cleanupFallbackLargeTitle,
          subtitle: aliveLarge.isEmpty ? t.cleanupFallbackLargeNone : t.filesItemsCount(aliveLarge.length),
          trailing: const SizedBox(),
        ),
      ]),
      if (aliveDups.isNotEmpty) ...[
        SectionTitle(
          t.cleanupFallbackCopiesSection,
          action: !_busy ? t.cleanupSelectExtras : null,
          onAction: !_busy ? () => _chooseDuplicateCopies(aliveDups) : null,
        ),
        for (final (index, group) in aliveDups.indexed) ...[
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 6, 4, 4),
            child: Text(t.cleanupDupGroupHeader(index + 1, group.length, LiveCore.size(group.first.bytes)),
                style: ts(11.5, color: Palette.faint)),
          ),
          GlassList(children: [
            for (final (itemIdx, item) in group.indexed)
              _fileRow(item, isKeeper: itemIdx == 0, dupGroup: group),
          ]),
        ],
      ],
      if (aliveLarge.isNotEmpty)
        _simpleCategory(t.cleanupFallbackLargeTitle, aliveLarge, t.cleanupLargeNone, ''),
    ]);
  }
}
