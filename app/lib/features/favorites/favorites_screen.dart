import 'package:material_ui/material_ui.dart';

import 'package:paranoic/core/core.dart';
import 'package:paranoic/core/live_core.dart';
import 'package:paranoic/design/controls.dart';
import 'package:paranoic/design/file_badge.dart';
import 'package:paranoic/design/glass2.dart';
import 'package:paranoic/design/haptics.dart';
import 'package:paranoic/design/icons.dart';
import 'package:paranoic/design/notice.dart';
import 'package:paranoic/design/prefs.dart';
import 'package:paranoic/design/pressable.dart';
import 'package:paranoic/design/theme.dart';
import 'package:paranoic/design/tool_page.dart';
import 'package:paranoic/features/files/folder_picker.dart';
import 'package:paranoic/features/tools/tools.dart' show openTool;
import 'package:paranoic/features/viewers/open_file.dart';
import 'package:paranoic/shell/navigation.dart' show showInFiles;
import 'package:paranoic/design/l10n.dart';

/// A place or a tool among the favourites. Files and folders are not here: they carry the star itself.
/// Stored as `kind|id|title|subtitle|icon` inside `Prefs('workspace.pins')`.
class _Pin {
  const _Pin(this.kind, this.id, this.title, this.subtitle, this.icon);
  final String kind; // 'tool' | 'place', and 'folder' of older versions
  final String id;
  final String title;
  final String subtitle;
  final String icon;

  String encode() => '$kind|$id|${title.replaceAll('|', ' ')}|${subtitle.replaceAll('|', ' ')}|$icon';

  static _Pin? decode(String raw) {
    final p = raw.split('|');
    if (p.length < 5) return null;
    return _Pin(p[0], p[1], p[2], p[3], p[4]);
  }
}

/// «Избранное»: places and tools as tiles, starred folders and files as a list.
class FavoritesScreen extends StatefulWidget {
  const FavoritesScreen({super.key, required this.core, required this.onNotice});
  final LiveCore core;
  final void Function(String) onNotice;
  /// False when opened inside a pushed ToolScaffold page from Home; true when rendered as the 5th tab.

  @override
  State<FavoritesScreen> createState() => _FavoritesScreenState();
}

class _FavoritesScreenState extends State<FavoritesScreen> {
  bool _editing = false;
  List<(String placeId, FileEntry entry)> _favourites = const [];
  bool _loadingFavs = false;

  static List<(String id, String title, String subtitle, String icon)> get _toolCatalog => [
    ('scanner', t.toolScannerTitle, t.toolScannerSubtitle, 'scan'),
    ('documents', t.categoryDocuments, t.workspaceDocsSub, 'documentCat'),
    ('transfer', t.toolTransferTitle, t.toolTransferSubtitle, 'qr'),
    ('storage', t.toolCleanupTitle, t.workspaceCleanupSub, 'broom'),
    ('trash', t.filesTrashTitle, t.workspaceTrashSub, 'trash'),
    ('search', t.commonSearch, t.workspaceSearchSub, 'search'),
    ('recent', t.recentTitle, t.workspaceRecentSub, 'clock'),
  ];

  @override
  void initState() {
    super.initState();
    widget.core.changes.addListener(_loadFavourites);
    _loadFavourites();
    _adoptFolderPins();
  }

  @override
  void dispose() {
    widget.core.changes.removeListener(_loadFavourites);
    super.dispose();
  }

  /// Folders pinned by older versions get the star, so there is one way to keep a folder at hand.
  Future<void> _adoptFolderPins() async {
    final core = widget.core;
    for (final pin in _loadPins()) {
      final sep = pin.id.indexOf('::');
      if (pin.kind != 'folder' || sep < 0) continue;
      final place = core.resolvePlace(pin.id.substring(0, sep));
      final path = pin.id.substring(sep + 2);
      if (place == null) continue;
      try {
        if (path.isNotEmpty && !core.isFavourite(place, path)) await core.toggleFavourite([(place, path)]);
      } catch (_) {
        continue; // The place is not connected now: the tile stays.
      }
      _savePins([
        for (final p in _loadPins())
          if (p.kind != pin.kind || p.id != pin.id) p else if (path.isEmpty) _Pin('place', place, p.title, p.subtitle, p.icon),
      ]);
    }
  }

  Future<void> _loadFavourites() async {
    final live = widget.core;
    if (_loadingFavs) return;
    _loadingFavs = true;
    try {
      final raw = await live.services.labelledFiles(favoritesLabel);
      final mapped = [
        for (final (placeId, e) in raw)
          (
            placeId,
            FileEntry(
              e.path,
              e.name,
              e.folder ? t.commonFolder : _fmtSize(e.bytes),
              folder: e.folder,
              bytes: e.bytes,
              modifiedMs: e.modifiedMs,
            ),
          ),
      ];
      mapped.sort((a, b) => a.$2.folder == b.$2.folder ? 0 : a.$2.folder ? -1 : 1);
      if (mounted) setState(() => _favourites = mapped);
    } catch (_) {
      // Ignore if label index is unavailable.
    } finally {
      _loadingFavs = false;
    }
  }

  static String _fmtSize(int bytes) {
    if (bytes >= 1 << 30) return t.sizeGb((bytes / (1 << 30)).toStringAsFixed(1).replaceAll('.', ','));
    if (bytes >= 1 << 20) return t.sizeMb((bytes / (1 << 20)).toStringAsFixed(1).replaceAll('.', ','));
    if (bytes >= 1 << 10) return t.sizeKb((bytes / (1 << 10)).round());
    return t.sizeBytes(bytes);
  }

  List<_Pin> _loadPins() => [
        for (final raw in Prefs.get<List<String>>('workspace.pins'))
          if (_Pin.decode(raw) case final pin? when pin.kind != 'safe' && (pin.kind != 'tool' || _toolCatalog.any((tool) => tool.$1 == pin.id))) pin,
      ];

  void _savePins(List<_Pin> pins) {
    Prefs.set('workspace.pins', [for (final p in pins) p.encode()]);
  }

  void _addPin(_Pin pin) {
    final cur = _loadPins();
    if (cur.any((p) => p.kind == pin.kind && p.id == pin.id)) {
      widget.onNotice(t.workspaceAlreadyPinned(pin.title));
      return;
    }
    Haptics.tap();
    _savePins([...cur, pin]);
    widget.onNotice(t.workspacePinnedValue(pin.title));
  }

  void _removeAt(int i) {
    final cur = _loadPins();
    if (i < 0 || i >= cur.length) return;
    Haptics.tap();
    cur.removeAt(i);
    _savePins(cur);
    if (cur.isEmpty && mounted) setState(() => _editing = false);
  }

  void _move(int i, int delta) {
    final cur = _loadPins();
    final j = i + delta;
    if (i < 0 || j < 0 || i >= cur.length || j >= cur.length) return;
    Haptics.tap();
    final item = cur.removeAt(i);
    cur.insert(j, item);
    _savePins(cur);
  }

  /// Places and folders show the place's title in the current language; the saved text is only a fallback.
  _Pin _shown(_Pin pin) {
    final core = widget.core;
    switch (pin.kind) {
      case 'place':
        final title = core.placeTitleById(core.resolvePlace(pin.id) ?? '');
        return title == null ? pin : _Pin(pin.kind, pin.id, title, pin.subtitle, pin.icon);
      case 'folder':
        final sep = pin.id.indexOf('::');
        if (sep < 0) return pin;
        final title = core.placeTitleById(core.resolvePlace(pin.id.substring(0, sep)) ?? '');
        if (title == null) return pin;
        final rootOnly = pin.id.substring(sep + 2).isEmpty;
        return _Pin(pin.kind, pin.id, rootOnly ? title : pin.title, rootOnly ? pin.subtitle : title, pin.icon);
    }
    return pin;
  }

  void _openPin(_Pin pin) {
    switch (pin.kind) {
      case 'tool':
        openTool(context, pin.id, widget.core, widget.onNotice);
      case 'place':
        showInFiles(context, pin.id, '');
      case 'folder':
        final sep = pin.id.indexOf('::');
        if (sep >= 0) {
          showInFiles(context, pin.id.substring(0, sep), pin.id.substring(sep + 2));
        } else {
          showInFiles(context, widget.core.places.firstOrNull?.id ?? '', pin.id);
        }
    }
  }

  Future<void> _toggle(String placeId, String path) async {
    Haptics.tap();
    try {
      final on = await widget.core.toggleFavourite([(placeId, path)]);
      widget.onNotice(on ? t.filesAddedToFavorites : t.filesRemovedFromFavorites);
    } catch (e, st) {
      notifyError(layer: 'files', code: 'FAV_TOGGLE_FAIL', summary: t.filesFavoritesUpdateFailed, error: e, stack: st);
    }
  }

  void _openFavourite(String placeId, FileEntry e) {
    if (e.folder) {
      showInFiles(context, placeId, e.id);
      return;
    }
    openFile(context, e, widget.onNotice, core: widget.core, placeId: placeId);
  }

  void _showAddMenu() {
    showGlassSheet<void>(
      context,
      title: t.workspacePinTitle,
      subtitle: t.workspacePinSubtitle,
      body: (sheet) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          GlassList(children: [
            GlassRow(
              icon: 'folder',
              title: t.workspacePinDeviceFolder,
              subtitle: t.workspacePinDeviceFolderSub,
              tint: Palette.sand,
              onTap: () async {
                Navigator.of(sheet).pop();
                await _pickFolderPin();
              },
            ),
          ]),
          if (widget.core.places.isNotEmpty) ...[
            const SizedBox(height: 12),
            Text(t.workspacePlacesSection, style: ts(10.5, weight: FontWeight.w600, color: Palette.faint).copyWith(letterSpacing: 0.7)),
            const SizedBox(height: 6),
            GlassList(children: [
              for (final p in widget.core.places)
                GlassRow(
                  icon: p.icon,
                  title: p.title,
                  subtitle: p.value ?? p.detail ?? t.placeDrive,
                  tint: Palette.blue,
                  onTap: () {
                    Navigator.of(sheet).pop();
                    _addPin(_Pin('place', p.id, p.title, p.value ?? t.commonFolders, p.icon));
                  },
                ),
            ]),
          ],
          const SizedBox(height: 12),
          Text(t.workspaceToolsSection, style: ts(10.5, weight: FontWeight.w600, color: Palette.faint).copyWith(letterSpacing: 0.7)),
          const SizedBox(height: 6),
          GlassList(children: [
            for (final (id, title, sub, icon) in _toolCatalog)
              GlassRow(
                icon: icon,
                title: title,
                subtitle: sub,
                tint: Palette.accent,
                onTap: () {
                  Navigator.of(sheet).pop();
                  _addPin(_Pin('tool', id, title, sub, icon));
                },
              ),
          ]),
        ],
      ),
    );
  }

  Future<void> _pickFolderPin() async {
    final core = widget.core;
    final picked = await pickFolder(context, core, title: t.workspacePinFolderTitle, action: t.workspacePinAction);
    if (picked == null || !mounted) return;
    final (placeId, folderPath) = picked;
    final placeTitle = core.placeTitleById(placeId) ?? core.places.firstOrNull?.title ?? '';
    final name = folderPath.isEmpty ? placeTitle : folderPath.split('/').where((s) => s.isNotEmpty).last;
    if (folderPath.isEmpty) return _addPin(_Pin('place', placeId, name, t.commonRoot, 'folder'));
    if (core.isFavourite(placeId, folderPath)) return widget.onNotice(t.workspaceAlreadyPinned(name));
    await _toggle(placeId, folderPath);
  }

  Color _colorFor(_Pin pin) => switch (pin.kind) {
        'folder' => Palette.sand,
        'place' => Palette.blue,
        _ => Palette.accent,
      };

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<Map<String, Object>>(
        valueListenable: Prefs.values,
        builder: (context, _, _) {
          final pins = _loadPins();
          final live = widget.core;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Action bar
              Row(children: [
                Expanded(
                  child: Text(
                    t.favoritesHint,
                    style: ts(13, weight: FontWeight.w600, color: Palette.faint),
                  ),
                ),
                if (pins.isNotEmpty) ...[
                  Pressable(
                    onTap: () => setState(() => _editing = !_editing),
                    child: Glass2(
                      depth: 1,
                      radius: 13,
                      tint: _editing ? Palette.accentWash : null,
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                      child: Row(mainAxisSize: MainAxisSize.min, children: [
                        RefIcon(_editing ? 'check' : 'edit', size: 14, color: _editing ? Palette.accent : Palette.text),
                        const SizedBox(width: 5),
                        Text(_editing ? t.commonDone : t.workspaceReorder, style: ts(12, weight: FontWeight.w600)),
                      ]),
                    ),
                  ),
                  const SizedBox(width: 8),
                ],
                Pressable(
                  onTap: _showAddMenu,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(13),
                      gradient: Palette.accentFill,
                    ),
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      RefIcon('plus', size: 14, color: Palette.ink),
                      const SizedBox(width: 5),
                      Text(t.workspacePinAction, style: ts(12, weight: FontWeight.w700, color: Palette.ink)),
                    ]),
                  ),
                ),
              ]),
              const SizedBox(height: 12),

              if (pins.isEmpty && _favourites.isEmpty)
                Glass2(
                  depth: 1,
                  radius: 21,
                  padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 28),
                  child: Column(children: [
                    IconDisc('star', size: 50, color: Palette.accent),
                    const SizedBox(height: 12),
                    Text(t.workspaceEmptyTitle, style: ts(15, weight: FontWeight.w700)),
                    const SizedBox(height: 5),
                    Text(
                      t.workspaceEmptyBody,
                      textAlign: TextAlign.center,
                      style: ts(12, height: 17, color: Palette.faint),
                    ),
                    const SizedBox(height: 14),
                    AccentButton(label: t.workspaceAddPin, icon: 'plus', onTap: _showAddMenu),
                  ]),
                ),
              if (pins.isNotEmpty)
                LayoutBuilder(builder: (context, box) {
                  final cols = box.maxWidth >= 720 ? 4 : box.maxWidth >= 520 ? 3 : 2;
                  return Column(
                    children: [
                      for (var i = 0; i < pins.length; i += cols)
                        Padding(
                          padding: EdgeInsets.only(bottom: i + cols < pins.length ? 10 : 0),
                          child: Row(children: [
                            for (var c = 0; c < cols; c++) ...[
                              if (c > 0) const SizedBox(width: 10),
                              Expanded(
                                child: i + c < pins.length
                                    ? _PinTile(
                                        pin: _shown(pins[i + c]),
                                        tint: _colorFor(pins[i + c]),
                                        editing: _editing,
                                        canLeft: i + c > 0,
                                        canRight: i + c < pins.length - 1,
                                        onTap: () => _editing ? null : _openPin(pins[i + c]),
                                        onLongPress: () => setState(() => _editing = !_editing),
                                        onMoveLeft: () => _move(i + c, -1),
                                        onMoveRight: () => _move(i + c, 1),
                                        onRemove: () => _removeAt(i + c),
                                      )
                                    : const SizedBox.shrink(),
                              ),
                            ],
                          ]),
                        ),
                    ],
                  );
                }),

              if (_favourites.isNotEmpty) ...[
                const SizedBox(height: 16),
                Padding(
                  padding: const EdgeInsets.only(left: 4, bottom: 8),
                  child: Row(children: [
                    RefIcon('star', size: 13, color: Palette.sand),
                    const SizedBox(width: 6),
                    Text(
                      t.workspaceFavoriteFilesSection,
                      style: ts(10.5, weight: FontWeight.w600, color: Palette.faint).copyWith(letterSpacing: 0.7),
                    ),
                  ]),
                ),
                GlassList(children: [
                  for (final (placeId, e) in _favourites)
                    GlassRow(
                      icon: e.folder ? 'folder' : fileCategoryIconName(e.name),
                      title: e.name,
                      subtitle: '${live.placeTitleById(placeId) ?? placeId} · ${e.detail}',
                      tint: e.folder ? Palette.sand : Palette.accent,
                      trailing: ToolButton(icon: 'star', size: 32, onTap: () => _toggle(placeId, e.id)),
                      onTap: () => _openFavourite(placeId, e),
                    ),
                ]),
              ],
            ],
          );
        },
      );
}

class _PinTile extends StatelessWidget {
  const _PinTile({
    required this.pin,
    required this.tint,
    required this.editing,
    required this.canLeft,
    required this.canRight,
    required this.onTap,
    required this.onLongPress,
    required this.onMoveLeft,
    required this.onMoveRight,
    required this.onRemove,
  });

  final _Pin pin;
  final Color tint;
  final bool editing, canLeft, canRight;
  final VoidCallback onTap, onLongPress, onMoveLeft, onMoveRight, onRemove;

  @override
  Widget build(BuildContext context) => GestureDetector(
        onLongPress: onLongPress,
        child: Pressable(
          onTap: onTap,
          child: Glass2(
            depth: 1,
            radius: 20,
            padding: const EdgeInsets.all(13),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(children: [
                  Container(
                    width: 38,
                    height: 38,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(13),
                      color: Palette.text.withValues(alpha: .07),
                      border: Border.all(color: Palette.text.withValues(alpha: .16)),
                    ),
                    child: Center(child: RefIcon(pin.icon, size: 19, color: tint)),
                  ),
                  const Spacer(),
                  if (editing)
                    Pressable(
                      onTap: onRemove,
                      child: Container(
                        width: 26,
                        height: 26,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: const Color(0x33FF6B6B),
                          border: Border.all(color: const Color(0x66FF8F85)),
                        ),
                        child: const Center(child: RefIcon('x', size: 13, color: Color(0xFFFFB4A8))),
                      ),
                    ),
                ]),
                const SizedBox(height: 10),
                Text(pin.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(13, weight: FontWeight.w600)),
                const SizedBox(height: 2),
                Text(pin.subtitle, maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(10.5, color: Palette.faint)),
                if (editing) ...[
                  const SizedBox(height: 8),
                  Row(children: [
                    Opacity(
                      opacity: canLeft ? 1 : .3,
                      child: Pressable(
                        onTap: canLeft ? onMoveLeft : () {},
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                          decoration: BoxDecoration(borderRadius: BorderRadius.circular(8), color: Palette.text.withValues(alpha: .08)),
                          child: RefIcon('back', size: 13, color: Palette.text),
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Opacity(
                      opacity: canRight ? 1 : .3,
                      child: Pressable(
                        onTap: canRight ? onMoveRight : () {},
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                          decoration: BoxDecoration(borderRadius: BorderRadius.circular(8), color: Palette.text.withValues(alpha: .08)),
                          child: RefIcon('next', size: 13, color: Palette.text),
                        ),
                      ),
                    ),
                  ]),
                ],
              ],
            ),
          ),
        ),
      );
}

/// Opens «Избранное» from the header of any tab or from Home.
void openFavorites(BuildContext context, LiveCore core, void Function(String) onNotice) {
  pushTool(
    context,
    ToolScaffold(
      title: t.labelFavorites,
      subtitle: t.workspaceSubtitle,
      body: FavoritesScreen(core: core, onNotice: onNotice),
    ),
  );
}
