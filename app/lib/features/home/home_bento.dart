import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'package:paranoic/core/core.dart';
import 'package:paranoic/core/live_core.dart';
import 'package:paranoic/design/file_badge.dart';
import 'package:paranoic/design/glass2.dart';
import 'package:paranoic/design/haptics.dart';
import 'package:paranoic/design/icons.dart';
import 'package:paranoic/design/prefs.dart';
import 'package:paranoic/design/pressable.dart';
import 'package:paranoic/design/theme.dart';
import 'package:paranoic/platform/core_vaults.dart' show CoreVaults;
import 'package:paranoic/features/files/drive_actions.dart' show showRemovableDriveSheet;
import 'package:paranoic/features/favorites/favorites_screen.dart' show openFavorites;
import 'package:paranoic/features/home/storage_meter.dart';
import 'package:paranoic/features/tools/live_backup.dart';
import 'package:paranoic/features/tools/tools.dart';
import 'package:paranoic/features/viewers/open_file.dart';
import 'package:paranoic/shell/navigation.dart' show showInFiles;
import 'package:paranoic/design/l10n.dart';

/// Home screen layout inside Paranoic's adaptive Glass2 / Palette theme:
/// 1) Storage card with translucent theme-adaptive physics pile capsule + legend
/// 2) 6-category strip (Фото · Видео · Аудио · Документы · Загрузки · Зашифрованные)
/// 3) Favourites, when there are any
/// 4) Full-width Recent files card (with privacy eye & quick clear)
class BentoHome extends StatefulWidget {
  const BentoHome({
    super.key,
    required this.core,
    this.active = true,
    required this.onNotice,
    required this.onConfigure,
    required this.onTasks,
    required this.onTab,
    required this.onCategory,
  });

  final ValueChanged<String> onCategory;
  final ValueChanged<int> onTab;
  final LiveCore core;
  final bool active;
  final void Function(String) onNotice;
  final VoidCallback onConfigure;
  final VoidCallback onTasks;

  @override
  State<BentoHome> createState() => _BentoHomeState();
}

class _BentoHomeState extends State<BentoHome> {
  final _gaugeTitle = GlobalKey(), _gaugeButton = GlobalKey();
  String? _selectedDriveId;
  int _selected = -1;
  List<(String placeId, FileEntry entry)>? _liveRecent;
  bool _loadingRecent = false;
  List<(String placeId, String path, bool folder)> _favourites = const [];
  Set<String>? _favouritesOf;

  @override
  void initState() {
    super.initState();
    unawaited(Future.wait([_loadRecent(), _loadFavourites()])
        .whenComplete(() => WidgetsBinding.instance.addPostFrameCallback((_) => widget.core.homeIsSettled())));
    widget.core.changes.addListener(_loadFavourites);
  }

  @override
  void dispose() {
    widget.core.changes.removeListener(_loadFavourites);
    super.dispose();
  }

  @override
  void didUpdateWidget(covariant BentoHome old) {
    super.didUpdateWidget(old);
    if (widget.active && !old.active) _loadRecent();
  }

  Future<void> _loadRecent() async {
    final live = widget.core;
    if (_loadingRecent) return;
    _loadingRecent = true;
    try {
      final list = await live.recentFiles();
      if (mounted) setState(() => _liveRecent = list);
    } catch (_) {
      // Ignore if unavailable; empty state handled cleanly.
    } finally {
      _loadingRecent = false;
    }
  }

  /// The first favourites, read again only when the stars changed.
  Future<void> _loadFavourites() async {
    final keys = widget.core.favouriteKeys;
    if (identical(keys, _favouritesOf)) return;
    _favouritesOf = keys;
    try {
      final found = await widget.core.services.labelledFiles(favoritesLabel);
      if (mounted) setState(() => _favourites = [for (final (place, e) in found) (place, e.path, e.folder)]);
    } catch (_) {}
  }

  Future<void> _clearRecent() async {
    Haptics.tap();
    final live = widget.core;
    try {
      await live.clearRecentFiles();
      if (mounted) {
        setState(() => _liveRecent = const []);
        widget.onNotice(t.homeRecentCleared);
      }
    } catch (_) {
      if (mounted) widget.onNotice(t.homeRecentClearFailed);
    }
  }

  static String _gb(double v) => v.toStringAsFixed(v >= 100 ? 0 : 1).replaceAll('.', ',');

  Color _toneColor(int tone) => switch (tone) {
        1 => Palette.green,
        2 => Palette.blue,
        3 => Palette.sand,
        _ => Palette.text,
      };

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Listenable.merge([widget.core.changes, widget.core.storageNeeded, Prefs.values, UiPrefs.motion]),
        builder: (context, _) {
          final externalDrives = widget.core.externalDrives;
          final activeDrive = _selectedDriveId == null
              ? null
              : externalDrives.where((d) => d.placeId == _selectedDriveId).firstOrNull;
          final activeDriveId = activeDrive?.placeId;
          final partialOnly = activeDrive == null && widget.core.partialStorageAccess;

          final disk = widget.core.deviceStorage;
          final double totalGbRaw = activeDrive != null ? activeDrive.totalGb : disk.totalGb;
          final double usedGbRaw = activeDrive != null ? activeDrive.usedGb : disk.usedGb;
          final realFrac = totalGbRaw <= 0 ? 0.0 : (usedGbRaw / totalGbRaw).clamp(0.0, 1.0);
          final fillFrac = realFrac;
          final totalGb = totalGbRaw > 0 ? totalGbRaw : 128.0;
          final usedGb = totalGb * fillFrac;
          final pct = (fillFrac * 100).round().clamp(0, 100);

          final healthLabel = pct >= 95 ? t.storageStatusCritical : pct >= 80 ? t.storageStatusLow : t.storageStatusOk;
          final healthColor = pct >= 95 ? const Color(0xFFE7A5A5) : pct >= 80 ? Palette.sand : Palette.green;

          final List<UsageShare> displayUsage;
          if (activeDrive != null) {
            displayUsage = activeDrive.usage;
          } else if (partialOnly) {
            displayUsage = usedGb > 0 ? [UsageShare('other', usedGb, Palette.accent.toARGB32())] : const [];
          } else {
            displayUsage = [
              ...widget.core.usage.where((u) => u.color != appsShareColor && u.color != systemShareColor).take(4),
              ...widget.core.usage.where((u) => u.color == appsShareColor),
              ...widget.core.usage.where((u) => u.color == systemShareColor),
            ];
          }
          final slices = buildTankSlices(displayUsage);
          final sel = !partialOnly && _selected >= 0 && _selected < slices.length ? _selected : -1;

          final showHistory = Prefs.get<bool>('home.history');
          final hideRecent = Prefs.get<bool>('home.hideRecent');

          final cardTitle = activeDrive != null
              ? '${activeDrive.title} · ${activeDrive.isUsb ? t.homeStorageUsbBadge : t.homeStorageSdBadge}'
              : t.homeDeviceStorage;

          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // 1. Storage card with the pile of files (Phone + per-drive USB/SD)
              Glass2(
                depth: 1,
                radius: 21,
                padding: const EdgeInsets.fromLTRB(12, 11, 12, 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(children: [
                      Expanded(
                        child: Text(
                          cardTitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: ts(12, weight: FontWeight.w600, color: Palette.text.withValues(alpha: .88)),
                        ),
                      ),
                      Row(mainAxisSize: MainAxisSize.min, children: [
                        StatusDot(healthColor, size: 6),
                        const SizedBox(width: 5),
                        Text(healthLabel, style: ts(11, color: Palette.faint)),
                      ]),
                    ]),
                    if (externalDrives.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: Row(children: [
                          _DrivePill(
                            icon: 'drive',
                            label: t.homeStoragePhoneTab,
                            selected: activeDriveId == null,
                            onTap: () {
                              Haptics.tap();
                              setState(() {
                                _selectedDriveId = null;
                                _selected = -1;
                              });
                            },
                          ),
                          for (final d in externalDrives) ...[
                            const SizedBox(width: 6),
                            _DrivePill(
                              icon: d.isUsb ? 'usb' : 'drive',
                              label: d.title,
                              selected: activeDriveId == d.placeId,
                              tint: d.isUsb ? Palette.green : Palette.sand,
                              onTap: () {
                                Haptics.tap();
                                setState(() {
                                  _selectedDriveId = d.placeId;
                                  _selected = -1;
                                });
                              },
                            ),
                          ],
                        ]),
                      ),
                    ],
                    const SizedBox(height: 9),
                    LayoutBuilder(
                      builder: (context, box) {
                        final h = (box.maxWidth * 0.44).clamp(128.0, 148.0);
                        return SizedBox(
                          height: h,
                          child: Stack(
                            children: [
                              Positioned.fill(
                                child: StorageTankGauge(
                                  key: ValueKey('tank:${activeDriveId ?? 'phone'}:$partialOnly'),
                                  slices: slices,
                                  totalGb: totalGb,
                                  selected: sel,
                                  active: widget.active,
                                  title: _gaugeTitle,
                                  button: _gaugeButton,
                                  onPick: partialOnly
                                      ? null
                                      : (i) {
                                          Haptics.tap();
                                          setState(() => _selected = sel == i ? -1 : i);
                                        },
                                ),
                              ),
                              Positioned(
                                left: 12,
                                right: 10,
                                top: 10,
                                child: Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Expanded(
                                      child: Align(
                                        alignment: Alignment.topLeft,
                                        heightFactor: 1,
                                        child: Column(
                                        key: _gaugeTitle,
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Row(
                                            crossAxisAlignment: CrossAxisAlignment.baseline,
                                            textBaseline: TextBaseline.alphabetic,
                                            children: [
                                              Text(
                                                '$pct',
                                                style: ts(28, height: 28, weight: FontWeight.w700).copyWith(
                                                  letterSpacing: -1.2,
                                                  fontFeatures: const [FontFeature.tabularFigures()],
                                                ),
                                              ),
                                              const SizedBox(width: 2),
                                              Text('%', style: ts(13, weight: FontWeight.w500, color: Palette.faint)),
                                            ],
                                          ),
                                          const SizedBox(height: 2),
                                          Text(
                                            sel >= 0
                                                ? t.homeSliceGb(slices[sel].title, _gb(slices[sel].gb))
                                                : (totalGbRaw <= 1 && usedGbRaw == 0
                                                    ? t.homeCalculating
                                                    : t.homeStorageUsedOfTotal(_gb(usedGb), _gb(totalGb))),
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: ts(
                                              11,
                                              weight: sel >= 0 ? FontWeight.w600 : FontWeight.w400,
                                              color: sel >= 0 ? slices[sel].color : Palette.faint,
                                            ),
                                          ),
                                        ],
                                      ),
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Row(
                                      key: _gaugeButton,
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Pressable(
                                          onTap: () => openTool(context, 'storage', widget.core, widget.onNotice),
                                          child: Container(
                                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                                            decoration: BoxDecoration(
                                              borderRadius: BorderRadius.circular(11),
                                              color: Colors.black.withValues(alpha: .32),
                                              border: Border.all(color: Palette.accent.withValues(alpha: .34)),
                                            ),
                                            child: Row(
                                              mainAxisSize: MainAxisSize.min,
                                              children: [
                                                RefIcon('broom', size: 13.5, color: Palette.accent),
                                                const SizedBox(width: 5),
                                                Text(
                                                  t.homeStorageAnalyzeAction,
                                                  style: ts(11.5, weight: FontWeight.w600, color: Palette.accent),
                                                ),
                                              ],
                                            ),
                                          ),
                                        ),
                                        if (activeDrive != null) ...[
                                          const SizedBox(width: 6),
                                          Pressable(
                                            onTap: () => unawaited(showRemovableDriveSheet(
                                              context,
                                              widget.core,
                                              activeDrive.placeId,
                                              activeDrive.title,
                                              widget.onNotice,
                                              onEjected: () {
                                                if (mounted) setState(() => _selectedDriveId = null);
                                              },
                                            )),
                                            child: Container(
                                              width: 28,
                                              height: 28,
                                              decoration: BoxDecoration(
                                                borderRadius: BorderRadius.circular(10),
                                                color: Colors.black.withValues(alpha: .32),
                                                border: Border.all(color: Palette.sand.withValues(alpha: .42)),
                                              ),
                                              child: Center(child: RefIcon('more', size: 15, color: Palette.sand)),
                                            ),
                                          ),
                                        ],
                                      ],
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        );
                      },
                    ),
                    const SizedBox(height: 9),
                    if (partialOnly)
                      Text(
                        t.homeStoragePartialNote,
                        style: ts(11, color: Palette.faint),
                      )
                    else if (slices.isNotEmpty)
                      SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: Row(
                          children: [
                            for (var i = 0; i < slices.length; i++) ...[
                              if (i > 0) const SizedBox(width: 6),
                              GestureDetector(
                                behavior: HitTestBehavior.opaque,
                                onTap: () {
                                  Haptics.tap();
                                  setState(() => _selected = sel == i ? -1 : i);
                                },
                                child: AnimatedContainer(
                                  duration: const Duration(milliseconds: 180),
                                  padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                                  decoration: BoxDecoration(
                                    borderRadius: BorderRadius.circular(10),
                                    color: sel == i
                                        ? Palette.text.withValues(alpha: .14)
                                        : Palette.text.withValues(alpha: .05),
                                    border: Border.all(
                                      color: sel == i
                                          ? slices[i].color.withValues(alpha: .85)
                                          : Palette.text.withValues(alpha: .12),
                                    ),
                                  ),
                                  child: Opacity(
                                    opacity: sel < 0 || sel == i ? 1.0 : 0.45,
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        StatusDot(slices[i].color, size: 6),
                                        const SizedBox(width: 5),
                                        Text(
                                          sel == i ? t.homeSliceGb(slices[i].title, _gb(slices[i].gb)) : slices[i].title,
                                          style: ts(
                                            11,
                                            weight: sel == i ? FontWeight.w600 : FontWeight.w500,
                                            color: sel == i ? Palette.text : Palette.muted,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 10),

              // 2. Airy 3×2 category bento grid (Layout 1)
              Builder(
                builder: (context) {
                  final cats = widget.core.categories.take(6).toList();
                  Widget tile(int index) {
                    final c = cats[index];
                    final tint = _toneColor(c.tone);
                    return Pressable(
                      onTap: () => widget.onCategory(c.id),
                      child: Glass2(
                        depth: 1,
                        radius: 18,
                        padding: const EdgeInsets.fromLTRB(11, 10, 11, 10),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Row(
                              children: [
                                Container(
                                  width: 32,
                                  height: 32,
                                  decoration: BoxDecoration(
                                    borderRadius: BorderRadius.circular(10),
                                    color: tint.withValues(alpha: .14),
                                    border: Border.all(color: tint.withValues(alpha: .32)),
                                  ),
                                  child: Center(child: RefIcon(c.icon, size: 17, color: tint)),
                                ),
                                const Spacer(),
                                if (c.id == 'vaults')
                                  const _VaultsState()
                                else
                                  Text(
                                    c.count == null ? '—' : '${c.count}',
                                    maxLines: 1,
                                    style: ts(11.5, weight: FontWeight.w500, color: Palette.faint).copyWith(
                                      fontFeatures: const [FontFeature.tabularFigures()],
                                    ),
                                  ),
                              ],
                            ),
                            const SizedBox(height: 8),
                            FittedBox(
                              fit: BoxFit.scaleDown,
                              alignment: Alignment.centerLeft,
                              child: Text(c.title, maxLines: 1, style: ts(12.5, weight: FontWeight.w600)),
                            ),
                          ],
                        ),
                      ),
                    );
                  }

                  return Column(
                    children: [
                      for (var row = 0; row < cats.length; row += 3) ...[
                        if (row > 0) const SizedBox(height: 8),
                        Row(
                          children: [
                            for (var col = 0; col < 3; col++) ...[
                              if (col > 0) const SizedBox(width: 8),
                              Expanded(
                                child: row + col < cats.length ? tile(row + col) : const SizedBox.shrink(),
                              ),
                            ],
                          ],
                        ),
                      ],
                    ],
                  );
                },
              ),
              const SizedBox(height: 10),
              if (shouldShowMonthlyBackupReminder(
                hasInternalData: widget.core.appPlaceId != null && widget.core.entries(widget.core.appPlaceId!, '').isNotEmpty,
              )) ...[
                Glass2(
                  depth: 1,
                  radius: 20,
                  tint: Palette.sand.withValues(alpha: .10),
                  padding: const EdgeInsets.all(13),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Container(
                          width: 32,
                          height: 32,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: Palette.sand.withValues(alpha: .18),
                            border: Border.all(color: Palette.sand.withValues(alpha: .36)),
                          ),
                          child: Center(child: RefIcon('upload', size: 16, color: Palette.sand)),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Text(t.backupHomeBannerTitle, style: ts(13, weight: FontWeight.w700)),
                            const SizedBox(height: 3),
                            Text(t.backupHomeBannerBody, style: ts(11.5, color: Palette.faint)),
                          ]),
                        ),
                      ]),
                      const SizedBox(height: 10),
                      Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        children: [
                          Pressable(
                            onTap: () => openTool(context, 'backup', widget.core, widget.onNotice),
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(11),
                                color: Palette.accent.withValues(alpha: .20),
                                border: Border.all(color: Palette.accent.withValues(alpha: .42)),
                              ),
                              child: Text(t.backupHomeBannerAction, style: ts(11.5, weight: FontWeight.w700, color: Palette.accent)),
                            ),
                          ),
                          Pressable(
                            onTap: () {
                              Haptics.tap();
                              snoozeMonthlyBackupReminder();
                              widget.onNotice(t.backupHomeSnoozedNotice);
                            },
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(11),
                                color: Palette.text.withValues(alpha: .06),
                                border: Border.all(color: Palette.text.withValues(alpha: .14)),
                              ),
                              child: Text(t.backupHomeBannerSnooze, style: ts(11.5, weight: FontWeight.w600, color: Palette.text)),
                            ),
                          ),
                          Pressable(
                            onTap: () {
                              Haptics.tap();
                              disableMonthlyBackupReminder();
                              widget.onNotice(t.backupHomeDisabledNotice);
                            },
                            child: Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 7),
                              child: Text(t.backupHomeBannerDisable, style: ts(11.5, color: Palette.faint)),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 10),
              ],

              if (_favourites.isNotEmpty) ...[
                Glass2(
                  depth: 1,
                  radius: 21,
                  padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    Pressable(
                      onTap: () => openFavorites(context, widget.core, widget.onNotice),
                      child: Row(children: [
                        Expanded(child: Text(t.labelFavorites, style: ts(13.5, weight: FontWeight.w600))),
                        RefIcon('chev', size: 15, color: Palette.faint),
                      ]),
                    ),
                    const SizedBox(height: 8),
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(children: [
                        for (final (index, (place, path, folder)) in _favourites.take(8).indexed) ...[
                          if (index > 0) const SizedBox(width: 6),
                          _DrivePill(
                            icon: folder ? 'folder' : fileCategoryIconName(path),
                            label: path.split('/').last,
                            selected: false,
                            tint: folder ? Palette.sand : Palette.accent,
                            onTap: () => folder
                                ? showInFiles(context, place, path)
                                : openFile(context, FileEntry(path, path.split('/').last, ''), widget.onNotice, core: widget.core, placeId: place),
                          ),
                        ],
                      ]),
                    ),
                  ]),
                ),
                const SizedBox(height: 10),
              ],

              // 3. Full-width Recent files card
              Glass2(
                depth: 1,
                radius: 21,
                padding: const EdgeInsets.all(12),
                child: _RecentCard(
                  core: widget.core,
                  showHistory: showHistory,
                  hideRecent: hideRecent,
                  liveRecent: _liveRecent,
                  onTogglePrivacy: () {
                    Haptics.tap();
                    Prefs.set('home.hideRecent', !hideRecent);
                  },
                  onClearRecent: _clearRecent,
                  onOpenAll: () => openTool(context, 'recent', widget.core, widget.onNotice),
                  onNotice: widget.onNotice,
                ),
              ),
            ],
          );
        },
      );
}

class _RecentCard extends StatelessWidget {
  const _RecentCard({
    required this.core,
    required this.showHistory,
    required this.hideRecent,
    required this.liveRecent,
    required this.onTogglePrivacy,
    required this.onClearRecent,
    required this.onOpenAll,
    required this.onNotice,
  });

  final LiveCore core;
  final bool showHistory;
  final bool hideRecent;
  final List<(String placeId, FileEntry entry)>? liveRecent;
  final VoidCallback onTogglePrivacy;
  final VoidCallback onClearRecent;
  final VoidCallback onOpenAll;
  final void Function(String) onNotice;

  static String _formatWhen(int? ms) {
    if (ms == null || ms <= 0) return t.homeTimeRecently;
    final d = DateTime.fromMillisecondsSinceEpoch(ms);
    final now = DateTime.now();
    final diff = DateTime(now.year, now.month, now.day).difference(DateTime(d.year, d.month, d.day)).inDays;
    final hh = d.hour.toString().padLeft(2, '0');
    final mm = d.minute.toString().padLeft(2, '0');
    if (diff == 0) return t.homeTimeToday(hh, mm);
    if (diff == 1) return t.homeTimeYesterday(hh, mm);
    return '${d.day.toString().padLeft(2, '0')}.${d.month.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final live = core;
    final items = <(String name, String sub, VoidCallback onTap)>[];
    if (showHistory) {
      for (final (placeId, e) in (liveRecent ?? const []).take(4)) {
        items.add((
          e.name,
          _formatWhen(e.modifiedMs),
          () => openFile(context, e, onNotice, core: live, placeId: placeId),
        ));
      }

    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(children: [
          Expanded(child: Text(t.homeRecentTitle, maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(13.5, weight: FontWeight.w600))),
          if (items.isNotEmpty)
            Pressable(
              onTap: onClearRecent,
              child: Padding(
                padding: const EdgeInsets.all(5),
                child: RefIcon('trash', size: 15, color: Palette.faint),
              ),
            ),
          const SizedBox(width: 2),
          Pressable(
            onTap: onTogglePrivacy,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 180),
              padding: const EdgeInsets.all(5),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(8),
                color: hideRecent ? Palette.sand.withValues(alpha: .18) : Colors.transparent,
              ),
              child: RefIcon(hideRecent ? 'eyeoff' : 'eye', size: 16, color: hideRecent ? Palette.sand : Palette.faint),
            ),
          ),
        ]),
        const SizedBox(height: 4),
        if (!showHistory)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 16),
            child: Text(t.homeRecentDisabled, style: ts(11, color: Palette.faint)),
          )
        else if (items.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 18),
            child: Text(
              t.homeRecentEmptyNote,
              style: ts(11, color: Palette.faint),
            ),
          )
        else
          for (var i = 0; i < items.length; i++) ...[
            if (i > 0) Container(height: 1, color: Palette.text.withValues(alpha: .08)),
            Pressable(
              onTap: hideRecent ? () => onNotice(t.homeRecentHiddenNote) : items[i].$3,
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Row(children: [
                  Container(
                    width: 28,
                    height: 28,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(8),
                      color: Palette.text.withValues(alpha: .07),
                      border: Border.all(color: Palette.text.withValues(alpha: .14)),
                    ),
                    child: Center(
                      child: RefIcon(
                        hideRecent ? 'documentCat' : fileCategoryIconName(items[i].$1),
                        size: 14,
                        color: hideRecent ? Palette.faint : Palette.accent,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          hideRecent ? '••••••••' : items[i].$1,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: ts(11.5, weight: FontWeight.w600),
                        ),
                        const SizedBox(height: 1),
                        Text(
                          items[i].$2,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: ts(9.5, color: Palette.faint),
                        ),
                      ],
                    ),
                  ),
                ]),
              ),
            ),
          ],
        const SizedBox(height: 6),
        Pressable(
          onTap: onOpenAll,
          child: Padding(
            padding: const EdgeInsets.only(top: 6, bottom: 2),
            child: Text(t.homeAllHistory, style: ts(11, weight: FontWeight.w500, color: Palette.accent)),
          ),
        ),
      ],
    );
  }
}

class _DrivePill extends StatelessWidget {
  const _DrivePill({
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
    this.tint,
  });

  final String icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;
  final Color? tint;

  @override
  Widget build(BuildContext context) {
    final accent = tint ?? Palette.accent;
    return Pressable(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(11),
          color: selected ? accent.withValues(alpha: .18) : Palette.text.withValues(alpha: .06),
          border: Border.all(
            color: selected ? accent.withValues(alpha: .46) : Palette.text.withValues(alpha: .12),
          ),
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          RefIcon(icon, size: 13, color: selected ? accent : Palette.faint),
          const SizedBox(width: 5),
          Text(
            label,
            style: ts(11, weight: selected ? FontWeight.w600 : FontWeight.w500, color: selected ? Palette.text : Palette.faint),
          ),
        ]),
      ),
    );
  }
}

/// The corner of the encrypted folders tile: a lock while all are closed, else how many are open.
class _VaultsState extends StatelessWidget {
  const _VaultsState();

  @override
  Widget build(BuildContext context) {
    final locked = RefIcon('lock', size: 14, color: Palette.faint);
    final open = CoreVaults.instance?.openCount;
    if (open == null) return locked;
    return ValueListenableBuilder(
      valueListenable: open,
      builder: (context, count, _) => count == 0
          ? locked
          : Row(mainAxisSize: MainAxisSize.min, children: [
              StatusDot(Palette.green, size: 6),
              const SizedBox(width: 4),
              Text('$count', style: ts(11.5, weight: FontWeight.w600, color: Palette.green)),
            ]),
    );
  }
}
