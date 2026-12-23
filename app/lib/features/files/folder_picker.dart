import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'package:paranoic/core/live_core.dart';
import 'package:paranoic/design/controls.dart';
import 'package:paranoic/design/file_badge.dart';
import 'package:paranoic/design/glass2.dart';
import 'package:paranoic/design/icons.dart';
import 'package:paranoic/design/notice.dart';
import 'package:paranoic/design/pressable.dart';
import 'package:paranoic/design/theme.dart';
import 'package:paranoic/design/tool_page.dart';
import 'package:paranoic/features/viewers/archive_viewer.dart' show RoundCheck;
import 'package:paranoic/services/core_services.dart';
import 'package:paranoic/design/l10n.dart';

/// Picks a folder of a writable place through the core: (place id, folder path), or null when cancelled.
Future<(String, String)?> pickFolder(BuildContext context, LiveCore core, {String? title,
    String? action, String? placeId, String path = ''}) async {
  final picked = await Navigator.of(context).push<List<(String, String)>>(MaterialPageRoute(builder: (_) =>
      _FolderPicker(core: core, title: title ?? t.pickerChooseFolder, action: action ?? t.pickerSelectThisFolder, placeId: placeId, path: path)));
  return picked?.firstOrNull;
}

/// Picks files of the connected places inside the app (no system picker, so nothing leaves the screen):
/// (place id, path) of each, or null when cancelled. [maxBytes] greys out larger files; [extensions]
/// (lowercase, without dot) restricts visible files while keeping all folders navigable.
Future<List<(String, String)>?> pickPlaceFiles(BuildContext context, LiveCore core, {String? title,
    String? action, int? maxBytes, Set<String>? extensions, bool multi = true}) =>
    Navigator.of(context).push<List<(String, String)>>(MaterialPageRoute(builder: (_) =>
        _FolderPicker(core: core, title: title ?? t.pickerChooseFiles, action: action ?? t.commonAdd, path: '', files: true, maxBytes: maxBytes, extensions: extensions, multi: multi)));

class _FolderPicker extends StatefulWidget {
  const _FolderPicker({required this.core, required this.title, required this.action, this.placeId, required this.path,
    this.files = false, this.maxBytes, this.extensions, this.multi = true});
  final LiveCore core;
  final String title, action;
  final String? placeId;
  final String path;
  /// Files are listed and chosen, not folders.
  final bool files;
  final int? maxBytes;
  final Set<String>? extensions;
  final bool multi;

  @override
  State<_FolderPicker> createState() => _FolderPickerState();
}

class _FolderPickerState extends State<_FolderPicker> {
  late final places = widget.files ? widget.core.readablePlaces : widget.core.targets;
  /// Chosen files: (place id, path) → size.
  final chosen = <(String, String), int>{};
  late String? place = widget.placeId ?? places.firstOrNull?.id;
  late List<String> path = widget.path.isEmpty ? [] : widget.path.split('/');
  late Future<List<EntryInfo>> folders = _load();

  final _searchCtrl = TextEditingController();
  Timer? _searchDebounce;
  List<EntryInfo>? _searchHits;
  bool _searching = false;
  int _searchGen = 0;

  @override
  void dispose() {
    _searchDebounce?.cancel();
    _searchCtrl.dispose();
    super.dispose();
  }

  bool _matchesExt(EntryInfo e) {
    final allowed = widget.extensions;
    if (e.folder || allowed == null || allowed.isEmpty) return true;
    return allowed.contains(fileExtensionOf(e.name).toLowerCase());
  }

  Future<List<EntryInfo>> _load() async {
    final id = place;
    if (id == null) return const [];
    final all = await widget.core.services.list(id, path.join('/'));
    return [for (final e in all) if ((e.folder || (widget.files && _matchesExt(e))) && !e.name.startsWith('.')) e]
      ..sort((a, b) => a.folder != b.folder ? (a.folder ? -1 : 1) : a.name.toLowerCase().compareTo(b.name.toLowerCase()));
  }

  void _onSearchChanged(String raw) {
    _searchDebounce?.cancel();
    final q = raw.trim();
    if (q.isEmpty) {
      setState(() {
        _searchHits = null;
        _searching = false;
      });
      return;
    }
    final id = place;
    if (id == null) return;
    final gen = ++_searchGen;
    setState(() => _searching = true);
    _searchDebounce = Timer(const Duration(milliseconds: 260), () async {
      try {
        final found = await widget.core.services.search(id, q, limit: 150);
        if (!mounted || gen != _searchGen) return;
        setState(() {
          _searchHits = [for (final e in found) if (widget.files ? (!e.folder && _matchesExt(e)) : e.folder) e];
          _searching = false;
        });
      } catch (_) {
        if (mounted && gen == _searchGen) setState(() { _searchHits = const []; _searching = false; });
      }
    });
  }

  void _go(VoidCallback change) => setState(() {
        change();
        _searchCtrl.clear();
        _searchHits = null;
        _searching = false;
        folders = _load();
      });

  Future<void> _newFolder() async {
    final id = place;
    if (id == null) return;
    final c = TextEditingController(text: t.jobNewFolder);
    String? name;
    try {
      name = await showGlassSheet<String>(context, title: t.jobNewFolder, avoidKeyboard: true, body: (sheet) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Glass2(depth: 1, radius: 14, padding: const EdgeInsets.symmetric(horizontal: 14), child: TextField(controller: c, autofocus: true,
                style: ts(15), cursorColor: Palette.accent, decoration: const InputDecoration(border: InputBorder.none))),
            const SizedBox(height: 12),
            AccentButton(label: t.commonCreate, icon: 'check', onTap: () => Navigator.of(sheet).pop(c.text.trim())),
          ]));
    } finally {
      c.dispose();
    }
    if (name == null || name.isEmpty || !mounted) return;
    final createdName = name;
    try {
      await widget.core.services.createFolder(id, path.join('/'), createdName);
      await Future<void>.delayed(const Duration(milliseconds: 250));
      if (!mounted) return;
      _go(() => path.add(createdName));
    } catch (_) {
      if (mounted) notify(t.filesCreateFolderFailed);
    }
  }

  Widget _file(String id, EntryInfo f, {bool showPath = false}) {
    final key = (id, f.path);
    final tooBig = widget.maxBytes != null && f.bytes > widget.maxBytes!;
    final on = chosen.containsKey(key);
    final parent = f.path.contains('/') ? f.path.substring(0, f.path.lastIndexOf('/')) : '';
    final sub = showPath && parent.isNotEmpty ? '${LiveCore.size(f.bytes)} · $parent' : LiveCore.size(f.bytes);
    return Opacity(opacity: tooBig ? .4 : 1, child: Pressable(
        onTap: tooBig ? () => notify(t.pickerFileTooLarge(LiveCore.size(widget.maxBytes!)))
            : () => setState(() {
              if (on) {
                chosen.remove(key);
              } else {
                if (!widget.multi) chosen.clear();
                chosen[key] = f.bytes;
              }
            }),
        child: Padding(padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8), child: Row(children: [
          FileFormatBadge(extension: fileExtensionOf(f.name), size: 28),
          const SizedBox(width: 12),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(f.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(14)),
            Text(sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(11, color: Palette.faint)),
          ])),
          RoundCheck(on: on),
        ]))));
  }

  @override
  Widget build(BuildContext context) {
    final id = place;
    final title = id == null ? '—' : widget.core.placeTitleById(id) ?? '—';
    final query = _searchCtrl.text.trim();
    final bottomPad = MediaQuery.paddingOf(context).bottom + 96;

    Widget buildList(List<EntryInfo>? items, {required bool showPath, required bool hasParent, Object? loadError, bool loading = false}) {
      if (loading) {
        return const Center(child: CircularProgressIndicator());
      }
      if (loadError != null) {
        return Center(child: Text(t.pickerReadFolderFailed, style: ts(13, color: Palette.faint)));
      }
      final list = items ?? const <EntryInfo>[];
      final totalRows = (hasParent ? 1 : 0) + list.length;
      if (totalRows == 0) {
        return Center(
          child: Text(
            showPath ? t.commonNothingFound : (widget.files ? t.commonFolderEmpty : t.pickerNoSubfolders),
            style: ts(13, color: Palette.faint),
          ),
        );
      }
      return Glass2(
        depth: 1,
        radius: 20,
        child: ListView.separated(
          padding: EdgeInsets.only(bottom: bottomPad),
          itemCount: totalRows,
          separatorBuilder: (_, _) => Container(height: 1, margin: const EdgeInsets.only(left: 42), color: Palette.text.withValues(alpha: .08)),
          itemBuilder: (context, idx) {
            if (hasParent && idx == 0) {
              return GlassRow(
                icon: 'back',
                title: t.pickerUp,
                subtitle: path.length == 1 ? title : path[path.length - 2],
                onTap: () => _go(path.removeLast),
              );
            }
            final f = list[idx - (hasParent ? 1 : 0)];
            if (f.folder) {
              return Pressable(
                onTap: () => _go(() {
                  if (showPath) {
                    path = f.path.split('/').where((s) => s.isNotEmpty).toList();
                  } else {
                    path.add(f.name);
                  }
                }),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 11),
                  child: Row(children: [
                    RefIcon('folder', size: 18, color: Palette.accent),
                    const SizedBox(width: 12),
                    Expanded(
                      child: showPath
                          ? Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                              Text(f.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(14)),
                              Text(f.path, maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(11, color: Palette.faint)),
                            ])
                          : Text(f.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(14)),
                    ),
                    RefIcon('chev', size: 13, color: Palette.faint),
                  ]),
                ),
              );
            }
            return Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: _file(id!, f, showPath: showPath),
            );
          },
        ),
      );
    }

    return ToolScaffold(
      title: widget.title,
      subtitle: [title, ...path].join(' / '),
      scroll: false,
      actions: [if (!widget.files) ToolButton(icon: 'plus', onTap: _newFolder)],
      bottom: Padding(
        padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
        child: Opacity(
          opacity: widget.files && chosen.isEmpty ? .45 : 1,
          child: AccentButton(
            label: widget.files ? '${widget.action}${chosen.isEmpty ? '' : ' (${chosen.length})'}' : widget.action,
            icon: 'check',
            onTap: id == null || (widget.files && chosen.isEmpty)
                ? () {}
                : () => Navigator.of(context).pop(widget.files ? chosen.keys.toList() : [(id, path.join('/'))]),
          ),
        ),
      ),
      body: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Glass2(
          depth: 1,
          radius: 16,
          padding: const EdgeInsets.only(left: 12, right: 6),
          child: Row(children: [
            RefIcon('search', size: 17, color: Palette.faint),
            const SizedBox(width: 8),
            Expanded(child: TextField(
              controller: _searchCtrl,
              onChanged: _onSearchChanged,
              style: ts(14),
              cursorColor: Palette.accent,
              decoration: InputDecoration(
                border: InputBorder.none,
                isDense: true,
                contentPadding: const EdgeInsets.symmetric(vertical: 11),
                hintText: widget.files ? t.pickerSearchFileIn(title) : t.pickerSearchFolderIn(title),
                hintStyle: ts(13.5, color: Palette.faint),
              ),
            )),
            if (query.isNotEmpty)
              Pressable(
                onTap: () => _onSearchChanged(''),
                child: Padding(padding: const EdgeInsets.all(6), child: RefIcon('x', size: 16, color: Palette.faint)),
              ),
          ]),
        ),
        const SizedBox(height: 10),
        SizedBox(
          height: 40,
          child: ListView(scrollDirection: Axis.horizontal, children: [
            for (final p in places)
              Padding(
                padding: const EdgeInsets.only(right: 6),
                child: GlassChip(
                  label: widget.core.placeTitleById(p.id) ?? p.name,
                  selected: p.id == place,
                  onTap: () => _go(() { place = p.id; path = []; }),
                ),
              ),
          ]),
        ),
        const SizedBox(height: 10),
        Expanded(
          child: query.isNotEmpty
              ? buildList(_searchHits, showPath: true, hasParent: false, loading: _searching)
              : FutureBuilder<List<EntryInfo>>(
                  future: folders,
                  builder: (context, snap) => buildList(
                    snap.data,
                    showPath: false,
                    hasParent: path.isNotEmpty,
                    loadError: snap.hasError ? snap.error : null,
                    loading: snap.data == null && !snap.hasError,
                  ),
                ),
        ),
      ]),
    );
  }
}
