import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:paranoic/core/live_core.dart';
import 'package:paranoic/design/controls.dart';
import 'package:paranoic/design/glass2.dart';
import 'package:paranoic/design/haptics.dart';
import 'package:paranoic/design/icons.dart';
import 'package:paranoic/design/l10n.dart';
import 'package:paranoic/design/prefs.dart';
import 'package:paranoic/design/theme.dart';
import 'package:paranoic/design/tool_page.dart';
import 'package:paranoic/features/files/delete_flow.dart' show confirmDeletion;
import 'package:paranoic/features/files/folder_picker.dart';
import 'package:paranoic/services/core_services.dart'
    show TrashCatalogStateInfo, TrashEntryStateInfo, TrashItemInfo, TrashStatsInfo;

const _kPageSize = 80;

/// Unified Trash v2 screen:
/// - Displays catalog health banners (`Locked` with Retry, `Corrupt` with Recover, `clockJumpPaused` with Confirm).
/// - Groups items into Recently Deleted, Unavailable Drives, and Recovered (Orphaned) files.
/// - Paginates large catalogs by 80 items, matches results by UUID (`succeededIds`), shows «Размер уточняется»
///   while background folder sizing runs, and allows restoring orphaned files into any chosen folder.
class TrashScreen extends StatefulWidget {
  const TrashScreen({super.key, required this.core, required this.notice});

  final LiveCore core;
  final void Function(String) notice;

  @override
  State<TrashScreen> createState() => _TrashScreenState();
}

class _TrashScreenState extends State<TrashScreen> {
  List<TrashItemInfo> _items = const [];
  TrashStatsInfo? _stats;
  bool _loading = true;
  bool _loadingMore = false;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    unawaited(_load(purgeExpired: true));
  }

  Future<void> _load({bool purgeExpired = false}) async {
    if (mounted) setState(() => _loading = true);
    try {
      if (purgeExpired) {
        final days = Prefs.get<int>('trash.days');
        await widget.core.services.trashPurgeExpired(days);
      }
      final stats = await widget.core.services.trashStats();
      widget.core.setTrashCount(stats.readyCount);
      if (stats.catalogState == TrashCatalogStateInfo.ready ||
          stats.catalogState == TrashCatalogStateInfo.recovering) {
        final page = await widget.core.services.trashListPage(0, _kPageSize);
        if (mounted) {
          setState(() {
            _stats = stats;
            _items = page;
          });
        }
      } else {
        if (mounted) {
          setState(() {
            _stats = stats;
            _items = const [];
          });
        }
      }
    } catch (_) {
      if (mounted) setState(() => _items = const []);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _loadMore() async {
    if (_loadingMore || _busy) return;
    setState(() => _loadingMore = true);
    try {
      final more = await widget.core.services.trashListPage(_items.length, _kPageSize);
      if (mounted && more.isNotEmpty) {
        setState(() => _items = [..._items, ...more]);
      }
    } finally {
      if (mounted) setState(() => _loadingMore = false);
    }
  }

  Future<void> _retryLocked() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await widget.core.services.trashRetryOpen();
      await _load(purgeExpired: false);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _recoverCorrupt() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await widget.core.services.trashRecoverCorrupt();
      Haptics.success();
      await _load(purgeExpired: false);
    } catch (_) {
      Haptics.error();
      widget.notice(t.trashActionFailed);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _confirmClockPurge() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final days = Prefs.get<int>('trash.days');
      final purged = await widget.core.services.trashConfirmClockPurge(days);
      Haptics.success();
      if (purged > 0) widget.notice(t.trashPurgedCount(purged));
      await _load(purgeExpired: false);
    } catch (_) {
      Haptics.error();
      widget.notice(t.trashActionFailed);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _rebindOfflineVolumes(List<TrashItemInfo> offlineItems) async {
    if (_busy || offlineItems.isEmpty) return;
    final placeIds = {for (final i in offlineItems) i.placeId};
    final ok = await confirmDeletion(
      context,
      [for (final pid in placeIds) widget.core.placeTitleById(pid) ?? t.spaceDevice],
      warning: t.trashRebindVolumeConfirm,
    );
    if (!ok || !mounted) return;
    setState(() => _busy = true);
    try {
      var rebound = 0;
      for (final pid in placeIds) {
        try {
          rebound += await widget.core.services.trashRebindVolume(pid);
        } catch (_) {}
      }
      if (rebound > 0) {
        Haptics.success();
        widget.notice(t.trashRebindVolumeDone(rebound));
      } else {
        widget.notice(t.trashRebindVolumeNone);
      }
      await _load(purgeExpired: false);
    } catch (_) {
      Haptics.error();
      widget.notice(t.trashActionFailed);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _restore(TrashItemInfo item) async {
    if (_busy || !item.available) return;
    if (item.state == TrashEntryStateInfo.orphaned) {
      await _restoreOrphanTo(item);
      return;
    }
    setState(() => _busy = true);
    try {
      final report = await widget.core.services.trashRestore([item.id]);
      final okIds = report.succeededIds.isNotEmpty
          ? report.succeededIds.toSet()
          : {if (report.items.isNotEmpty) item.id};
      if (okIds.contains(item.id)) {
        final next = [for (final i in _items) if (i.id != item.id) i];
        if (mounted) setState(() => _items = next);
        widget.core.invalidateListings();
        unawaited(widget.core.notifyMediaAdded([for (final s in report.items) (s.placeId, s.path)]));
        Haptics.success();
        final restoredName = report.items.isNotEmpty ? report.items.first.path.split('/').last : item.name;
        widget.notice(restoredName == item.name ? t.trashRestored(item.name) : t.trashRestored(restoredName));
      } else {
        Haptics.error();
        widget.notice(t.trashActionFailed);
      }
    } catch (_) {
      Haptics.error();
      widget.notice(t.trashActionFailed);
    } finally {
      if (mounted) setState(() => _busy = false);
      await _refreshStatsOnly();
    }
  }

  Future<void> _restoreOrphanTo(TrashItemInfo item) async {
    final picked = await pickFolder(
      context,
      widget.core,
      title: t.trashRestoreToAction,
      action: t.trashRestoreToAction,
      placeId: item.placeId,
      path: '',
    );
    if (picked == null || !mounted) return;
    setState(() => _busy = true);
    try {
      final spot = await widget.core.services.trashRestoreTo(
        item.id,
        picked.$1,
        picked.$2,
        fileName: item.name,
      );
      final next = [for (final i in _items) if (i.id != item.id) i];
      if (mounted) setState(() => _items = next);
      widget.core.invalidateListings();
      unawaited(widget.core.notifyMediaAdded([(spot.placeId, spot.path)]));
      Haptics.success();
      widget.notice(t.trashRestored(spot.path.split('/').last));
    } catch (_) {
      Haptics.error();
      widget.notice(t.trashActionFailed);
    } finally {
      if (mounted) setState(() => _busy = false);
      await _refreshStatsOnly();
    }
  }

  Future<void> _purgeAllAvailable() async {
    if (_busy) return;
    final stats = _stats;
    final availCount = stats != null ? (stats.readyCount - stats.unavailableCount).clamp(0, stats.readyCount) : 0;
    if (availCount <= 0) {
      widget.notice(t.trashVolumeOffline);
      return;
    }
    final ok = await confirmDeletion(
      context,
      [t.commonObjectsCount(availCount)],
      warning: t.trashEmptyAllConfirm,
    );
    if (!ok || !mounted) return;
    setState(() => _busy = true);
    try {
      final report = await widget.core.services.trashPurgeAllAvailable();
      final count = report.succeededIds.isNotEmpty ? report.succeededIds.length : report.items.length;
      if (count > 0) {
        Haptics.success();
        widget.notice(t.trashPurgedCount(count));
      }
      if (report.failed.isNotEmpty) {
        Haptics.error();
        widget.notice(t.trashActionFailed);
      }
      await _load(purgeExpired: false);
    } catch (_) {
      Haptics.error();
      widget.notice(t.trashActionFailed);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _purge(List<TrashItemInfo> targets) async {
    if (_busy || targets.isEmpty) return;
    final available = [for (final i in targets) if (i.available) i];
    if (available.isEmpty) {
      widget.notice(t.trashVolumeOffline);
      return;
    }
    final ok = await confirmDeletion(
      context,
      [for (final i in available) i.name],
      warning: t.trashPurgeOneConfirm,
    );
    if (!ok || !mounted) return;
    setState(() => _busy = true);
    try {
      final ids = [for (final i in available) i.id];
      final report = await widget.core.services.trashPurge(ids);
      // Match purged entries strictly by UUID (`succeededIds`), falling back to spot match only for fakes.
      final removedIds = report.succeededIds.isNotEmpty
          ? report.succeededIds.toSet()
          : <String>{
              for (final i in available)
                if (report.items.any((s) => s.placeId == i.placeId && s.path == i.path)) i.id,
            };
      if (removedIds.isNotEmpty) {
        final next = [for (final i in _items) if (!removedIds.contains(i.id)) i];
        if (mounted) setState(() => _items = next);
        Haptics.success();
        widget.notice(
          removedIds.length == 1 && targets.length == 1
              ? t.trashDeletedForever
              : t.trashPurgedCount(removedIds.length),
        );
      }
      if (report.failed.isNotEmpty) {
        Haptics.error();
        widget.notice(t.trashActionFailed);
      }
    } catch (_) {
      Haptics.error();
      widget.notice(t.trashActionFailed);
    } finally {
      if (mounted) setState(() => _busy = false);
      await _refreshStatsOnly();
    }
  }

  Future<void> _refreshStatsOnly() async {
    try {
      final stats = await widget.core.services.trashStats();
      widget.core.setTrashCount(stats.readyCount);
      if (mounted) setState(() => _stats = stats);
    } catch (_) {
      unawaited(widget.core.refreshTrashCount());
    }
  }

  static String _sizeText(int bytes) {
    if (bytes >= 1 << 30) return '${(bytes / (1 << 30)).toStringAsFixed(1)} GB';
    if (bytes >= 1 << 20) return '${(bytes / (1 << 20)).toStringAsFixed(1)} MB';
    if (bytes >= 1 << 10) return '${(bytes / (1 << 10)).toStringAsFixed(0)} KB';
    return '$bytes B';
  }

  static String _iconOf(TrashItemInfo item) {
    if (item.folder) return 'folder';
    final kind = item.detectedKind ?? '';
    if (kind.startsWith('image/')) return 'photoCat';
    if (kind.startsWith('video/')) return 'videoCat';
    if (kind.startsWith('audio/')) return 'audioCat';
    if (kind.contains('zip') || kind.contains('7z')) return 'archive';
    final dot = item.name.lastIndexOf('.');
    final ext = dot > 0 ? item.name.substring(dot + 1).toLowerCase() : '';
    if (const {'jpg', 'jpeg', 'png', 'webp', 'heic', 'heif', 'gif', 'bmp', 'avif'}.contains(ext)) return 'photoCat';
    if (const {'mp4', 'mkv', 'mov', 'webm', 'avi', '3gp', 'm4v'}.contains(ext)) return 'videoCat';
    if (const {'mp3', 'flac', 'ogg', 'opus', 'wav', 'm4a', 'aac'}.contains(ext)) return 'audioCat';
    if (const {'zip', '7z', 'tar', 'gz', 'rar'}.contains(ext)) return 'archive';
    return 'documentCat';
  }

  static Color _tintOf(TrashItemInfo item) => switch (_iconOf(item)) {
        'folder' => Palette.sand,
        'photoCat' => Palette.blue,
        'videoCat' => Palette.green,
        'audioCat' => Palette.sand,
        _ => Palette.text,
      };

  String _detailOf(TrashItemInfo item, int retentionDays) {
    final parts = <String>[];
    final placeName = widget.core.placeById(item.placeId)?.name;
    if (item.state == TrashEntryStateInfo.orphaned) {
      if (placeName != null && placeName.isNotEmpty) parts.add(placeName);
      if (item.detectedKind != null && item.detectedKind!.isNotEmpty && item.detectedKind != 'application/octet-stream') {
        parts.add(item.detectedKind!);
      }
    } else {
      final slash = item.path.lastIndexOf('/');
      final parent = slash > 0 ? item.path.substring(0, slash) : '';
      final where = [
        if (placeName != null && placeName.isNotEmpty) placeName,
        if (parent.isNotEmpty) parent,
      ].join('/');
      if (where.isNotEmpty) parts.add(where);
    }

    if (item.sizePending) {
      parts.add(t.trashSizePending);
    } else if (item.bytes > 0 || !item.folder) {
      final formatted = _sizeText(item.bytes);
      parts.add(item.approx ? '≥ $formatted' : formatted);
    }

    if (!item.available) {
      parts.add(t.trashVolumeOffline);
    } else if (item.state == TrashEntryStateInfo.ready && item.deletedMs > 0) {
      final expiresMs = item.deletedMs + retentionDays * Duration.millisecondsPerDay;
      final leftMs = expiresMs - DateTime.now().millisecondsSinceEpoch;
      final daysLeft = (leftMs / Duration.millisecondsPerDay).ceil();
      parts.add(daysLeft <= 0 ? t.trashExpiresToday : t.trashExpiresInDays(daysLeft));
    }
    return parts.join(' · ');
  }

  Widget _buildRow(TrashItemInfo item, int retentionDays) => Opacity(
        opacity: item.available ? 1.0 : 0.55,
        child: GlassRow(
          icon: _iconOf(item),
          tint: item.available ? _tintOf(item) : Palette.faint,
          title: item.name,
          subtitle: _detailOf(item, retentionDays),
          trailing: item.available
              ? Row(mainAxisSize: MainAxisSize.min, children: [
                  ToolButton(icon: 'undo', onTap: () => _restore(item)),
                  const SizedBox(width: 4),
                  ToolButton(icon: 'x', onTap: () => _purge([item])),
                ])
              : null,
        ),
      );

  Widget _buildStatusBanner({
    required String title,
    required String body,
    required String actionLabel,
    required String actionIcon,
    required VoidCallback onAction,
  }) =>
      Glass2(
        depth: 1,
        radius: 16,
        padding: const EdgeInsets.all(14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            RefIcon('shield', size: 17, color: Palette.sand),
            const SizedBox(width: 8),
            Expanded(child: Text(title, style: ts(14, weight: FontWeight.w600, color: Palette.sand))),
          ]),
          const SizedBox(height: 6),
          Text(body, style: ts(12.5, color: Palette.faint, height: 1.4)),
          const SizedBox(height: 10),
          AccentButton(label: actionLabel, icon: actionIcon, onTap: _busy ? () {} : onAction),
        ]),
      );

  @override
  Widget build(BuildContext context) {
    final retentionDays = Prefs.get<int>('trash.days');
    final stats = _stats;
    final catalogState = stats?.catalogState ?? TrashCatalogStateInfo.ready;
    final recentItems = [for (final i in _items) if (i.state == TrashEntryStateInfo.ready && i.available) i];
    final offlineItems = [for (final i in _items) if (i.state == TrashEntryStateInfo.ready && !i.available) i];
    final orphanedItems = [
      for (final i in _items)
        if (i.state == TrashEntryStateInfo.orphaned || i.state == TrashEntryStateInfo.needsAttention) i,
    ];
    final totalVisible = (stats?.readyCount ?? 0) + (stats?.orphanedCount ?? 0);
    final totalBytes = stats?.totalBytes ?? _items.fold<int>(0, (sum, i) => sum + i.bytes);
    final availableReadyCount = stats != null ? (stats.readyCount - stats.unavailableCount).clamp(0, stats.readyCount) : recentItems.length;
    final remaining = totalVisible > _items.length ? totalVisible - _items.length : 0;

    final subtitle = _loading
        ? t.commonWorking
        : catalogState == TrashCatalogStateInfo.locked
            ? t.trashLockedTitle
            : catalogState == TrashCatalogStateInfo.corrupt
                ? t.trashCorruptTitle
                : _items.isEmpty
                    ? t.commonEmpty
                    : totalBytes > 0
                        ? '${t.commonObjectsCount(totalVisible > 0 ? totalVisible : _items.length)} · ${_sizeText(totalBytes)}'
                        : t.commonObjectsCount(totalVisible > 0 ? totalVisible : _items.length);

    return ToolScaffold(
      title: t.trashTitle,
      subtitle: subtitle,
      actions: [
        ToolButton(icon: 'refresh', onTap: _busy ? () {} : () => unawaited(_load())),
        if (catalogState == TrashCatalogStateInfo.ready && availableReadyCount > 0)
          ToolButton(
            icon: 'trash',
            onTap: _busy ? () {} : () => unawaited(_purgeAllAvailable()),
          ),
      ],
      body: _loading
          ? const Center(child: Padding(padding: EdgeInsets.all(24), child: CircularProgressIndicator(strokeWidth: 2)))
          : catalogState == TrashCatalogStateInfo.locked
              ? _buildStatusBanner(
                  title: t.trashLockedTitle,
                  body: t.trashLockedBody,
                  actionLabel: t.trashRetryAction,
                  actionIcon: 'refresh',
                  onAction: _retryLocked,
                )
              : catalogState == TrashCatalogStateInfo.corrupt
                  ? _buildStatusBanner(
                      title: t.trashCorruptTitle,
                      body: t.trashCorruptBody,
                      actionLabel: t.trashRecoverOrphansAction,
                      actionIcon: 'undo',
                      onAction: _recoverCorrupt,
                    )
                  : _items.isEmpty
                      ? EmptyState(icon: 'trash', title: t.commonEmpty, remark: t.trashEmptyNote(retentionDays))
                      : Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Glass2(
                              depth: 1,
                              radius: 14,
                              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                              child: Row(children: [
                                RefIcon('info', size: 15, color: Palette.faint),
                                const SizedBox(width: 8),
                                Expanded(child: Text(t.trashPrivacyBanner, style: ts(11.5, color: Palette.faint))),
                              ]),
                            ),
                            if (stats?.clockJumpPaused == true) ...[
                              const SizedBox(height: 10),
                              _buildStatusBanner(
                                title: t.trashClockJumpTitle,
                                body: t.trashClockJumpBody,
                                actionLabel: t.trashClockJumpConfirm,
                                actionIcon: 'check',
                                onAction: _confirmClockPurge,
                              ),
                            ],
                            if (recentItems.isNotEmpty) ...[
                              const SizedBox(height: 12),
                              if (offlineItems.isNotEmpty || orphanedItems.isNotEmpty) ...[
                                Padding(
                                  padding: const EdgeInsets.fromLTRB(4, 0, 4, 6),
                                  child: Text(t.trashSectionRecent, style: ts(12, weight: FontWeight.w600, color: Palette.faint)),
                                ),
                              ],
                              GlassList(children: [for (final item in recentItems) _buildRow(item, retentionDays)]),
                            ],
                            if (offlineItems.isNotEmpty) ...[
                              const SizedBox(height: 12),
                              Padding(
                                padding: const EdgeInsets.fromLTRB(4, 0, 4, 6),
                                child: Text(t.trashSectionOffline, style: ts(12, weight: FontWeight.w600, color: Palette.faint)),
                              ),
                              GlassList(children: [for (final item in offlineItems) _buildRow(item, retentionDays)]),
                              const SizedBox(height: 8),
                              GhostButton(
                                label: t.trashRebindVolumeAction,
                                icon: 'refresh',
                                onTap: _busy ? () {} : () => unawaited(_rebindOfflineVolumes(offlineItems)),
                              ),
                            ],
                            if (orphanedItems.isNotEmpty) ...[
                              const SizedBox(height: 12),
                              Padding(
                                padding: const EdgeInsets.fromLTRB(4, 0, 4, 4),
                                child: Text(t.trashSectionOrphaned, style: ts(12, weight: FontWeight.w600, color: Palette.sand)),
                              ),
                              Padding(
                                padding: const EdgeInsets.fromLTRB(4, 0, 4, 6),
                                child: Text(t.trashOrphanedHint, style: ts(11.5, color: Palette.faint)),
                              ),
                              GlassList(children: [for (final item in orphanedItems) _buildRow(item, retentionDays)]),
                            ],
                            if (remaining > 0) ...[
                              const SizedBox(height: 10),
                              GhostButton(
                                label: _loadingMore ? t.commonWorking : t.trashLoadMore(remaining),
                                icon: 'refresh',
                                onTap: _loadingMore ? () {} : _loadMore,
                              ),
                            ],
                          ],
                        ),
    );
  }
}
