part of 'files_screen.dart';

/// A file's picture: its thumbnail when it has one, the folder glyph, or the dynamic format badge.
class _Glyph extends StatelessWidget {
  const _Glyph({required this.entry, this.size = 42});
  final FileEntry entry;
  final double size;

  @override
  Widget build(BuildContext context) {
    if (entry.folder) {
      return Container(decoration: BoxDecoration(borderRadius: BorderRadius.circular(size * .28), color: Palette.accentWash,
          border: Border.all(color: Palette.accentWash)),
          child: Center(child: RefIcon('folder', size: size * .55, color: Palette.accent)));
    }
    final live = LiveCore.active;
    if (live != null && Prefs.get<bool>('files.thumbs') && photoExtensions.contains(entry.extension)) {
      final localPath = live.localPathForEntry(entry);
      if (localPath != null) {
        final decodePx = (size * 2.5).round().clamp(96, 320);
        final provider = localFileImageProvider(localPath, maxSide: decodePx);
        if (provider != null) {
          return ClipRRect(
            borderRadius: BorderRadius.circular(size * .24),
            child: Image(
              image: provider,
              fit: BoxFit.cover,
              width: size,
              height: size,
              gaplessPlayback: true,
              errorBuilder: (_, _, _) => _format(size),
              frameBuilder: (_, child, frame, sync) => frame != null || sync ? child : _format(size),
            ),
          );
        }
      }
      return _LiveFileThumb(key: ValueKey('ft:${entry.id}:${entry.bytes}:${entry.modifiedMs}'), entry: entry, size: size, fallback: _format(size));
    }
    return _format(size);
  }

  Widget _format(double size) => FileFormatBadge(extension: entry.extension, size: size);
}

class _LiveFileThumb extends StatefulWidget {
  const _LiveFileThumb({super.key, required this.entry, required this.size, required this.fallback});
  final FileEntry entry;
  final double size;
  final Widget fallback;

  @override
  State<_LiveFileThumb> createState() => _LiveFileThumbState();
}

class _LiveFileThumbState extends State<_LiveFileThumb> {
  ThumbHandle? _handle;
  Uint8List? _bytes;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant _LiveFileThumb oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.entry.id != widget.entry.id || oldWidget.entry.modifiedMs != widget.entry.modifiedMs) {
      _handle?.cancel();
      _bytes = null;
      _load();
    }
  }

  void _load() {
    final h = LiveCore.active?.requestFileThumb(
      widget.entry,
      onData: (b) { if (mounted) setState(() => _bytes = b); },
    );
    _handle = h;
    if (h?.initial != null) _bytes = h!.initial;
  }

  @override
  void dispose() {
    _handle?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final bytes = _bytes;
    if (bytes == null) return widget.fallback;
    final decodePx = (widget.size * 2).round().clamp(64, 256);
    return ClipRRect(
      borderRadius: BorderRadius.circular(widget.size * .24),
      child: Image.memory(bytes, fit: BoxFit.cover, width: widget.size, height: widget.size, gaplessPlayback: true, cacheWidth: decodePx),
    );
  }
}

// Rows and tiles sit on the shared blur of the file panel.
class _Row extends StatelessWidget {
  const _Row({required this.entry, required this.selected, required this.focused, required this.selecting, required this.onTap,
    required this.onDoubleTap, required this.onLongPress, required this.onMenu});
  final FileEntry entry;
  final bool selected, focused, selecting;
  final VoidCallback onTap, onLongPress;
  final VoidCallback? onDoubleTap, onMenu;

  @override
  Widget build(BuildContext context) {
    final compact = Prefs.get<String>('files.density') == 'compact';
    final glyph = compact ? 34.0 : 42.0;
    final highlighted = selected || focused;
    return GestureDetector(
      onLongPress: onLongPress,
      onDoubleTap: onDoubleTap,
      child: Pressable(
        onTap: onTap,
        child: Glass2(
          depth: 1,
          blur: false,
          radius: 18,
          tint: highlighted ? Palette.accentWash : null,
          padding: EdgeInsets.fromLTRB(10, compact ? 5 : 9, onMenu == null ? 10 : 4, compact ? 5 : 9),
          child: Row(children: [
            if (selecting)
              Padding(padding: const EdgeInsets.only(right: 10), child: _Check(on: selected)),
            SizedBox(width: glyph, height: glyph, child: Stack(fit: StackFit.expand, children: [
              _Glyph(entry: entry, size: glyph),
            ])),
            const SizedBox(width: 12),
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(entry.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(14, weight: FontWeight.w500)),
              const SizedBox(height: 2),
              Text(entry.detail, maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(11.5, color: Palette.faint)),
            ])),
            if (onMenu != null)
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: onMenu,
                child: Padding(padding: EdgeInsets.all(compact ? 6 : 10), child: RefIcon('more', size: 18, color: Palette.faint)),
              ),
          ]),
        ),
      ),
    );
  }
}

class _Tile extends StatelessWidget {
  const _Tile({required this.entry, required this.selected, required this.onTap, required this.onLongPress});
  final FileEntry entry;
  final bool selected;
  final VoidCallback onTap, onLongPress;

  @override
  Widget build(BuildContext context) => GestureDetector(onLongPress: onLongPress, child: Pressable(onTap: onTap, child: Glass2(depth: 1, blur: false,
      radius: 18, tint: selected ? Palette.accentWash : null, padding: const EdgeInsets.all(8), child: Column(children: [
        Expanded(child: Center(child: SizedBox(width: 48, height: entry.folder ? 48 : 58, child: _Glyph(entry: entry, size: 48)))),
        const SizedBox(height: 6),
        Text(entry.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(11.5, weight: FontWeight.w500)),
        Text(entry.detail.split(' · ').first, maxLines: 1, style: ts(10, color: Palette.faint)),
      ]))));
}

class _Check extends StatelessWidget {
  const _Check({required this.on});
  final bool on;

  @override
  Widget build(BuildContext context) => AnimatedContainer(duration: const Duration(milliseconds: 160), width: 22, height: 22,
      decoration: BoxDecoration(shape: BoxShape.circle, color: on ? Palette.accent : Colors.transparent,
          border: Border.all(color: on ? Palette.accent : const Color(0x80FFFFFF), width: 1.5)),
      child: on ? Center(child: RefIcon('check', size: 13, color: Palette.ink)) : null);
}

class _SelectionBar extends StatelessWidget {
  const _SelectionBar({
    required this.count,
    required this.allSelected,
    required this.onToggleAll,
    required this.onClear,
    required this.onAction,
  });
  final int count;
  final bool allSelected;
  final VoidCallback onToggleAll;
  final VoidCallback onClear;
  final void Function(FileAction) onAction;

  @override
  Widget build(BuildContext context) => Glass2(depth: 1, radius: 18, tint: Palette.accentWash, padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
      child: Row(children: [
        Pressable(onTap: onClear, child: Padding(padding: const EdgeInsets.all(8), child: RefIcon('x', size: 18, color: Palette.text))),
        Text(t.filesSelectedCount(count), style: ts(13, weight: FontWeight.w600)),
        const Spacer(),
        Pressable(
          onTap: onToggleAll,
          child: Padding(
            padding: const EdgeInsets.all(8),
            child: RefIcon('check', size: 18, color: allSelected ? Palette.accent : Palette.text),
          ),
        ),
        for (final action in const [FileAction.share, FileAction.copy, FileAction.move, FileAction.delete, FileAction.more])
          Pressable(onTap: () => onAction(action), child: Padding(padding: const EdgeInsets.all(8),
              child: RefIcon(action.icon, size: 19, color: action == FileAction.delete ? const Color(0xFFFFB4A8) : Palette.text))),
      ]));
}

class _HubHairlineList extends StatelessWidget {
  const _HubHairlineList({required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var i = 0; i < children.length; i++) ...[
            if (i > 0) Container(height: 1, color: Palette.text.withValues(alpha: .08)),
            children[i],
          ],
        ],
      );
}

class _HubPlaceRow extends StatelessWidget {
  const _HubPlaceRow({
    required this.icon,
    required this.tint,
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.onMenu,
  });
  final String icon, title, subtitle;
  final Color tint;
  final VoidCallback onTap;
  final VoidCallback? onMenu;

  @override
  Widget build(BuildContext context) => Pressable(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 11),
          child: Row(children: [
            Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(12),
                color: Palette.text.withValues(alpha: .07),
                border: Border.all(color: Palette.text.withValues(alpha: .15)),
              ),
              child: Center(child: RefIcon(icon, size: 18, color: tint)),
            ),
            const SizedBox(width: 11),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(13.5, weight: FontWeight.w600)),
                const SizedBox(height: 1),
                Text(
                  subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: ts(11, color: Palette.faint),
                ),
              ]),
            ),
            if (onMenu != null) ...[
              const SizedBox(width: 4),
              Pressable(
                onTap: onMenu!,
                child: Padding(
                  padding: const EdgeInsets.all(6),
                  child: RefIcon('more', size: 17, color: Palette.text),
                ),
              ),
            ] else ...[
              const SizedBox(width: 8),
              RefIcon('chev', size: 15, color: Palette.faint.withValues(alpha: .7)),
            ],
          ]),
        ),
      );
}

class _HubToolTile extends StatelessWidget {
  const _HubToolTile({
    required this.icon,
    required this.tint,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });
  final String icon, title, subtitle;
  final Color tint;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Pressable(
        onTap: onTap,
        child: Glass2(
          depth: 1,
          radius: 20,
          padding: const EdgeInsets.all(13),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(13),
                  color: Palette.text.withValues(alpha: .07),
                  border: Border.all(color: Palette.text.withValues(alpha: .16)),
                ),
                child: Center(child: RefIcon(icon, size: 19, color: tint)),
              ),
              const SizedBox(height: 10),
              Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(13, weight: FontWeight.w600)),
              const SizedBox(height: 2),
              Text(subtitle, maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(10.5, color: Palette.faint)),
            ],
          ),
        ),
      );
}

/// The Files tabs: pinned ones first with a pin, the others with a close cross. A long press pins or unpins.
class _Tabs extends StatelessWidget {
  const _Tabs({required this.tabs, required this.current, required this.onSelect, required this.onClose, required this.onPin,
    required this.onAdd});
  final List<(String, bool)> tabs;
  final int current;
  final ValueChanged<int> onSelect, onClose, onPin;
  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) => SizedBox(height: 36, child: Row(children: [
        Expanded(child: ListView.separated(scrollDirection: Axis.horizontal, itemCount: tabs.length,
          separatorBuilder: (_, _) => const SizedBox(width: 6),
          itemBuilder: (context, i) {
            final (title, pinned) = tabs[i];
            final on = i == current;
            return GestureDetector(onLongPress: () => onPin(i), child: Pressable(onTap: () => onSelect(i), child: AnimatedContainer(
              duration: const Duration(milliseconds: 200), padding: const EdgeInsets.only(left: 11, right: 4),
              decoration: BoxDecoration(borderRadius: BorderRadius.circular(13), color: on ? Palette.accentWash : Palette.text.withValues(alpha: .06),
                  border: Border.all(color: on ? Palette.accent.withValues(alpha: .4) : Palette.text.withValues(alpha: .12))),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                RefIcon(pinned ? 'pin' : 'folder', size: 14, color: on ? Palette.accent : Palette.faint),
                const SizedBox(width: 7),
                ConstrainedBox(constraints: const BoxConstraints(maxWidth: 140), child: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis,
                    style: ts(12.5, weight: on ? FontWeight.w600 : FontWeight.w400))),
                if (pinned || tabs.length == 1) const SizedBox(width: 8)
                else Pressable(onTap: () => onClose(i), child: Padding(padding: const EdgeInsets.all(6),
                    child: RefIcon('x', size: 12, color: Palette.faint))),
              ]))));
          })),
        const SizedBox(width: 6),
        _Round(icon: 'plus', onTap: onAdd),
      ]));
}

class _Round extends StatelessWidget {
  const _Round({required this.icon, required this.onTap, this.enabled = true, this.active = false});
  final String icon;
  final VoidCallback onTap;
  final bool enabled, active;

  @override
  Widget build(BuildContext context) => Opacity(opacity: enabled ? 1 : .35, child: Pressable(onTap: enabled ? onTap : () {},
      child: SizedBox(width: 36, height: 36, child: active
          ? DecoratedBox(decoration: BoxDecoration(borderRadius: BorderRadius.circular(12), gradient: Palette.accentFill),
              child: Center(child: RefIcon(icon, size: 16, color: Palette.ink)))
          : Glass2(depth: 1, radius: 12, child: Center(child: RefIcon(icon, size: 16, color: Palette.text))))));
}

/// The second pane of the two-pane mode: another place to copy or move the selection into.
class _SecondPane extends StatefulWidget {
  const _SecondPane({required this.core, required this.from, required this.picked, required this.onNotice, required this.onDone});
  final LiveCore core;
  final String from;
  final List<FileEntry> picked;
  final void Function(String) onNotice;
  final VoidCallback onDone;

  @override
  State<_SecondPane> createState() => _SecondPaneState();
}

class _SecondPaneState extends State<_SecondPane> {
  late String place = widget.core.places.map((p) => p.id).firstWhere((id) => id != widget.from, orElse: () => widget.from);
  final path = <String>[];

  /// Copies or moves the files picked on the left into this pane's folder: real core jobs, shown in Tasks.
  void send(bool copy) {
    if (widget.picked.isEmpty) return;
    final src = widget.core.placeById(widget.from);
    final dst = widget.core.targets.where((target) => target.id == place).firstOrNull;
    if (src == null || dst == null) return widget.onNotice(t.filesReadOnlyPlace);
    widget.core.transferAt(src.id, widget.picked, dst, move: !copy, folder: path.join('/')).then(
      (vaultCopiedOnly) {
        if (vaultCopiedOnly) widget.onNotice(t.vaultCopyOnlyNotice);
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
    widget.onDone();
  }

  @override
  Widget build(BuildContext context) {
    final list = widget.core.entries(place, path.join('/'));
    return Glass2(radius: 26, padding: const EdgeInsets.all(10), child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(children: [
        _Round(icon: 'back', enabled: path.isNotEmpty, onTap: () => setState(path.removeLast)),
        const SizedBox(width: 8),
        Expanded(child: Pressable(onTap: () => showGlassSheet(context, title: t.filesSecondPane, body: (sheet) => GlassList(children: [
          for (final p in widget.core.places)
            GlassRow(icon: p.icon, title: p.title, subtitle: p.value, onTap: () { Navigator.of(sheet).pop(); setState(() { place = p.id; path.clear(); }); }),
        ])), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text([widget.core.placeTitleById(place) ?? '', ...path].last, maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(14, weight: FontWeight.w600)),
          Text(t.filesSecondPaneSwitch, style: ts(10.5, color: Palette.faint)),
        ]))),
      ]),
      const SizedBox(height: 8),
      Row(children: [
        Expanded(child: Opacity(opacity: widget.picked.isEmpty ? .45 : 1, child: AccentButton(label: t.filesCopyHere, onTap: () => send(true)))),
        const SizedBox(width: 6),
        Expanded(child: Opacity(opacity: widget.picked.isEmpty ? .45 : 1, child: GhostButton(label: t.filesMoveShort, onTap: () => send(false)))),
      ]),
      Padding(padding: const EdgeInsets.fromLTRB(4, 8, 4, 6), child: Text(widget.picked.isEmpty ? t.filesSelectInLeftPane
          : t.filesSelectedLeft(widget.picked.length), style: ts(11.5, color: Palette.faint))),
      for (final e in list.take(10))
        Pressable(onTap: () => e.folder ? setState(() => path.add(e.name)) : null, child: Padding(padding: const EdgeInsets.symmetric(vertical: 7, horizontal: 4),
          child: Row(children: [
            RefIcon(e.folder ? 'folder' : fileCategoryIconName(e.name), size: 17, color: e.folder ? Palette.accent : Palette.text),
            const SizedBox(width: 10),
            Expanded(child: Text(e.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(13))),
            Text(e.detail.split(' · ').last, style: ts(11, color: Palette.faint)),
          ]))),
    ]));
  }
}

class _Crumbs extends StatelessWidget {
  const _Crumbs({required this.place, required this.path, required this.onGo});
  final String place;
  final List<String> path;
  final void Function(int) onGo;

  @override
  Widget build(BuildContext context) => SingleChildScrollView(scrollDirection: Axis.horizontal, reverse: true, child: Row(children: [
        Pressable(onTap: () => onGo(0), child: Row(children: [
          RefIcon('home', size: 15, color: Palette.faint),
          const SizedBox(width: 5),
          Text(place, style: ts(12.5, color: path.isEmpty ? Palette.text : Palette.faint)),
        ])),
        for (var i = 0; i < path.length; i++) ...[
          Padding(padding: EdgeInsets.symmetric(horizontal: 4), child: RefIcon('chev', size: 12, color: Palette.faint)),
          Pressable(onTap: () => onGo(i + 1), child: Text(path[i], style: ts(12.5, color: i == path.length - 1 ? Palette.text : Palette.faint))),
        ],
      ]));
}

class _Segment extends StatelessWidget {
  const _Segment({required this.view, required this.onChange});
  final _View view;
  final ValueChanged<_View> onChange;

  @override
  Widget build(BuildContext context) => Glass2(depth: 1, radius: 12, padding: const EdgeInsets.all(3), child: Stack(children: [
        AnimatedPositioned(duration: const Duration(milliseconds: 260), curve: Curves.easeOutBack, left: view == _View.list ? 0 : 32, top: 0,
            width: 30, height: 30, child: Container(decoration: BoxDecoration(borderRadius: BorderRadius.circular(9),
                gradient: Palette.accentFill))),
        Row(children: [
          for (final (v, icon) in const [(_View.list, 'list'), (_View.grid, 'grid')]) ...[
            if (v == _View.grid) const SizedBox(width: 2),
            Pressable(onTap: () => onChange(v), child: SizedBox(width: 30, height: 30, child: Center(child: TweenAnimationBuilder<Color?>(
              tween: ColorTween(end: view == v ? Palette.ink : Palette.text), duration: const Duration(milliseconds: 200),
              builder: (context, c, _) => RefIcon(icon, size: 15, color: c!))))),
          ],
        ]),
      ]));
}

/// The Fold left column: places and quick links.
class _Places extends StatelessWidget {
  const _Places({
    required this.current,
    required this.places,
    this.disconnectedServers = const [],
    this.cloudSubtitle,
    required this.onPick,
    this.onConnectServer,
    required this.onNotice,
    required this.onTool,
    required this.onFolder,
    this.onAttach,
  });
  final ValueChanged<String> onFolder;
  /// Connects a device folder; only with the real core.
  final VoidCallback? onAttach;
  final String current;
  final List<Place> places;
  final List<SavedServerInfo> disconnectedServers;
  final String? cloudSubtitle;
  final ValueChanged<String> onPick;
  final Future<void> Function(SavedServerInfo)? onConnectServer;
  final void Function(String) onNotice;
  final ValueChanged<String> onTool;

  @override
  Widget build(BuildContext context) {
    Widget item(String icon, String title, String? sub, bool on, VoidCallback tap) => Padding(padding: const EdgeInsets.only(bottom: 4),
        child: Pressable(onTap: tap, child: AnimatedContainer(duration: const Duration(milliseconds: 200),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
          decoration: BoxDecoration(borderRadius: BorderRadius.circular(14), color: on ? Palette.accentWash : Colors.transparent,
              border: Border.all(color: on ? Palette.accentWash : Colors.transparent)),
          child: Row(children: [
            RefIcon(icon, size: 18, color: on ? Palette.accent : Palette.text),
            const SizedBox(width: 10),
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(13, weight: on ? FontWeight.w600 : FontWeight.w400)),
              if (sub != null) Text(sub, maxLines: 1, style: ts(10.5, color: Palette.faint)),
            ])),
          ]))));
    Widget head(String title) => Padding(padding: const EdgeInsets.fromLTRB(10, 6, 0, 6), child: Text(title, style: ts(11.5, weight: FontWeight.w600, color: Palette.faint)));
    return Glass2(radius: 26, padding: const EdgeInsets.all(8), child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      head(t.filesStoragesHeader),
      for (final p in places) item(p.icon, p.title, p.value ?? p.detail, p.id == current, () => onPick(p.id)),
      for (final s in disconnectedServers)
        item('cloud', s.label, s.rememberPassword ? t.cloudTapToConnect : t.cloudAskPasswordSub, false, () {
          if (onConnectServer != null) unawaited(onConnectServer!(s));
        }),
      if (onAttach != null) item('plus', t.filesConnectFolder, null, false, onAttach!),
      item('cloud', t.cloudTitle, cloudSubtitle ?? t.filesNotConnected, false, () => onTool('servers')),
      const SizedBox(height: 6),
      head(t.filesQuickAccessHeader),
      item('bookmark', t.filesBookmarks, 'DCIM, Documents', false, () => showGlassSheet(context, title: t.filesBookmarks, body: (sheet) => GlassList(children: [
        for (final f in const ['DCIM', 'Documents'])
          GlassRow(icon: 'bookmark', title: f, subtitle: t.placeInternal, tint: Palette.sand, onTap: () { Navigator.of(sheet).pop(); onFolder(f); }),
      ]))),
      item('images', t.filesRecentShort, null, false, () => onTool('recent')),
      item('trash', t.filesTrashTitle, null, false, () => onTool('trash')),
    ]));
  }
}

/// The Fold right column: the focused file's picture, actions and properties.
class _Preview extends StatelessWidget {
  const _Preview({required this.entry, required this.onOpen, required this.onAction, required this.where});
  /// The place the entry is in.
  final String where;

  static String _day(int ms) {
    final d = DateTime.fromMillisecondsSinceEpoch(ms);
    final months = [t.monthJan, t.monthFeb, t.monthMar, t.monthApr, t.monthMay, t.monthJun, t.monthJul, t.monthAug, t.monthSep, t.monthOct, t.monthNov, t.monthDec];
    return '${d.day} ${months[d.month - 1]} ${d.year}';
  }
  final FileEntry entry;
  final VoidCallback onOpen;
  final void Function(FileAction) onAction;

  @override
  Widget build(BuildContext context) => Glass2(radius: 26, padding: const EdgeInsets.all(12), child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        AspectRatio(aspectRatio: 4 / 3, child: ClipRRect(borderRadius: BorderRadius.circular(18), child: AnimatedSwitcher(
          duration: const Duration(milliseconds: 220),
          child: Container(key: ValueKey(entry.id), color: const Color(0x14FFFFFF), child: Center(child: _Glyph(entry: entry, size: 64))),
        ))),
        const SizedBox(height: 10),
        Text(entry.name, style: ts(15, weight: FontWeight.w600)),
        Text(entry.detail, style: ts(11.5, color: Palette.faint)),
        const SizedBox(height: 10),
        Row(children: [
          for (final (action, label) in [(FileAction.open, t.fileOpen), (FileAction.share, t.fileShare), (FileAction.more, t.fileMore)])
            Expanded(child: Pressable(onTap: action == FileAction.open ? onOpen : () => onAction(action), child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 2),
              child: Glass2(depth: 1, radius: 14, padding: const EdgeInsets.symmetric(vertical: 8), child: Column(children: [
                RefIcon(action.icon, size: 18, color: Palette.text),
                const SizedBox(height: 4),
                Text(label, style: ts(10.5)),
              ]))))),
        ]),
        const SizedBox(height: 12),
        Text(t.fileProperties, style: ts(13, weight: FontWeight.w600)),
        const SizedBox(height: 6),
        for (final (k, v) in [(t.filesPropType, entry.extension.toUpperCase()), (t.filesPropSize, entry.detail.split(' · ').first),
          (t.filesPropModified, entry.modifiedMs == null ? '—' : _day(entry.modifiedMs!)), (t.filesPropLocation, where)])
          Padding(padding: const EdgeInsets.symmetric(vertical: 3), child: Row(children: [
            Expanded(child: Text(k, style: ts(11.5, color: Palette.faint))),
            Text(v, style: ts(11.5, weight: FontWeight.w500)),
          ])),
      ]));
}
