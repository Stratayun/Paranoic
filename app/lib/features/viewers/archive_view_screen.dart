part of 'live_viewers.dart';

/// A ZIP or 7z browsed without unpacking; «Извлечь» unpacks it whole into a new folder beside it.
class LiveArchiveViewer extends StatefulWidget {
  const LiveArchiveViewer({super.key, required this.file, required this.onNotice});
  final PlaceFile file;
  final void Function(String) onNotice;

  @override
  State<LiveArchiveViewer> createState() => _LiveArchiveViewerState();
}

class _LiveArchiveViewerState extends State<LiveArchiveViewer> {
  final selected = <String>{};
  List<ArchiveEntryInfo>? entries;
  String? error;
  final path = <String>[];
  Uint8List _password = Uint8List(0);
  bool busy = false;
  final int _lockEpoch = secretsLocked.value;
  bool _locked = false;

  @override
  void initState() {
    super.initState();
    secretsLocked.addListener(_onSecretsLocked);
    _load();
  }

  void _onSecretsLocked() {
    if (secretsLocked.value == _lockEpoch || _locked) return;
    _locked = true;
    _password.fillRange(0, _password.length, 0);
    _password = Uint8List(0);
    entries = null;
    selected.clear();
    if (mounted) {
      setState(() {});
      closeAtLock(context);
    }
  }

  @override
  void dispose() {
    secretsLocked.removeListener(_onSecretsLocked);
    _password.fillRange(0, _password.length, 0);
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final list = await widget.file.services.archiveList(widget.file.placeId, widget.file.path, _password);
      if (mounted && !_locked) setState(() { entries = list; error = null; });
    } on PasswordNeeded {
      if (mounted && !_locked) _askPassword(_load);
    } catch (_) {
      if (mounted) setState(() => error = _unavailable);
    }
  }

  void _askPassword(Future<void> Function() then) {
    final c = TextEditingController();
    var shown = false;
    showGlassSheet<void>(
      context,
      title: t.archivePasswordTitle,
      subtitle: widget.file.name,
      avoidKeyboard: true,
      body: (sheet) => StatefulBuilder(
        builder: (context, setModal) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Glass2(
            depth: 1,
            radius: 14,
            padding: const EdgeInsets.only(left: 14, right: 6),
            child: Row(children: [
              Expanded(
                child: TextField(
                  controller: c,
                  obscureText: !shown,
                  autofocus: true,
                  enableSuggestions: false,
                  autocorrect: false,
                  enableIMEPersonalizedLearning: false,
                  style: ts(14.5),
                  cursorColor: Palette.accent,
                  decoration: InputDecoration(border: InputBorder.none, hintText: t.commonPassword),
                ),
              ),
              Pressable(
                onTap: () => setModal(() => shown = !shown),
                child: Padding(
                  padding: const EdgeInsets.all(6),
                  child: PeekEye(open: shown, color: Palette.faint, size: 22),
                ),
              ),
            ]),
          ),
          const SizedBox(height: 10),
          AccentButton(
            label: t.fileOpen,
            icon: 'lock',
            onTap: () {
              _password.fillRange(0, _password.length, 0);
              _password = Uint8List.fromList(utf8.encode(c.text));
              c.clear();
              Navigator.of(sheet).pop();
              then();
            },
          ),
        ]),
      ),
    ).whenComplete(() {
      c.clear();
      c.dispose();
    });
  }

  /// Folders and files directly inside `path`, from the flat entry list (folders may be implied by file paths).
  List<(String, bool, int)> _children() {
    final prefix = path.isEmpty ? '' : '${path.join('/')}/';
    final folders = <String>{}, files = <String, int>{};
    for (final e in entries ?? const <ArchiveEntryInfo>[]) {
      final p = e.path.endsWith('/') ? e.path.substring(0, e.path.length - 1) : e.path;
      if (!p.startsWith(prefix) || p == prefix) continue;
      final rest = p.substring(prefix.length);
      final slash = rest.indexOf('/');
      if (slash >= 0) { folders.add(rest.substring(0, slash)); }
      else if (e.folder) { folders.add(rest); }
      else { files[rest] = e.size; }
    }
    return [for (final f in folders.toList()..sort()) (f, true, 0), for (final f in files.keys.toList()..sort()) (f, false, files[f]!)];
  }

  Future<void> _extract({bool onlySelected = false}) async {
    if (busy) return;
    final picked = onlySelected ? selected.toList() : null;
    final dot = widget.file.name.lastIndexOf('.');
    final base = dot > 0 ? widget.file.name.substring(0, dot) : t.archiveExtractAllFolder(widget.file.name);
    final folder = picked != null && picked.isNotEmpty ? t.archiveExtractSelectedFolder(base) : base;
    if ((entries ?? const []).any((e) => e.encrypted) && _password.isEmpty) {
      return _askPassword(() => _extract(onlySelected: onlySelected));
    }
    setState(() => busy = true);
    try {
      await LongWork.run(widget.file.services, 'archive', t.workUnpacking, () => widget.file.services.archiveExtract(
        widget.file.placeId,
        widget.file.path,
        _password,
        widget.file.parent,
        folder,
        entries: picked,
      ));
      Haptics.success();
      if (mounted && onlySelected) setState(selected.clear);
      widget.onNotice(t.archiveExtractedTo(folder));
    } on WorkStopped {
      widget.onNotice(t.workStopped);
    } on PasswordNeeded {
      if (mounted && !_locked) _askPassword(() => _extract(onlySelected: onlySelected));
    } catch (_) {
      Haptics.error();
      widget.onNotice(t.archiveExtractFailed(folder));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final list = entries;
    final files = list?.where((e) => !e.folder).length ?? 0;
    final weak = list?.any((e) => e.weak) ?? false;
    return ToolScaffold(
      title: widget.file.name, subtitle: list == null ? t.labelArchive : t.commonKindFilesCount(widget.file.name.toLowerCase().endsWith('.7z') ? '7z' : 'ZIP', files),
      actions: [
        if (list != null) ToolButton(icon: 'info', onTap: () => showGlassSheet<void>(context, title: widget.file.name, body: (_) => GlassList(children: [
          GlassRow(icon: 'archive', title: widget.file.name.toLowerCase().endsWith('.7z') ? t.archiveKind7z : t.archiveKindZip,
              subtitle: list.any((e) => e.encrypted) ? t.archiveWithPassword : t.archiveWithoutPassword, trailing: const SizedBox()),
          GlassRow(icon: 'shield', title: t.archiveSafetyCheck, subtitle: t.archiveSafetySub,
              tint: Palette.green, trailing: const SizedBox()),
          GlassRow(icon: 'storageclean', title: t.archiveTotalSize, subtitle: t.archiveSizeInFiles(_size(list.fold<int>(0, (s, e) => s + e.size)), files), trailing: const SizedBox()),
          if (weak) GlassRow(icon: 'pulse', title: t.archiveWeakCryptoTitle, subtitle: t.archiveWeakCryptoSub, tint: Palette.sand, trailing: const SizedBox()),
        ]))),
      ],
      bottom: list == null ? null : ActionBar(leading: Text(selected.isEmpty ? t.commonNothingSelected : t.commonSelectedColon(selected.length),
          style: ts(13, weight: FontWeight.w500)), items: [
        ('download', busy ? t.archiveExtracting : selected.isEmpty ? t.commonAll : t.archiveExtract,
            () => _extract(onlySelected: selected.isNotEmpty)),
        ('expand', t.viewerOpenWithShort, () => widget.file.services.openWith(widget.file.placeId, widget.file.path)
            .then((ok) => notify(ok ? t.openingElsewhere : t.viewerNoAppShort))),
      ]),
      body: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (error case final e?) ...[
          _failure(e),
          const SizedBox(height: 10),
          GhostButton(label: t.commonRetry, icon: 'refresh', onTap: () {
            setState(() { error = null; entries = null; });
            _load();
          }),
        ]
        else if (list == null) const Padding(padding: EdgeInsets.all(30), child: Center(child: CircularProgressIndicator()))
        else ...[
          Row(children: [
            Pressable(onTap: () => setState(path.clear), child: Padding(padding: const EdgeInsets.all(6),
                child: Text(widget.file.name, style: ts(13, weight: FontWeight.w600, color: path.isEmpty ? Palette.text : Palette.faint)))),
            for (var i = 0; i < path.length; i++) ...[
              RefIcon('chev', size: 13, color: Palette.faint),
              Pressable(onTap: () => setState(() => path.removeRange(i + 1, path.length)), child: Padding(padding: const EdgeInsets.all(6),
                  child: Text(path[i], style: ts(13, weight: FontWeight.w600, color: i == path.length - 1 ? Palette.text : Palette.faint)))),
            ],
          ]),
          const SizedBox(height: 6),
          GlassList(children: [
            for (final (name, folder, size) in _children())
              GlassRow(icon: folder ? 'folder' : fileCategoryIconName(name), title: name, subtitle: folder ? t.commonFolder : _size(size),
                  tint: folder ? Palette.accent : null,
                  trailing: folder ? null : RoundCheck(on: selected.contains([...path, name].join('/'))),
                  onTap: () => setState(() {
                    final key = [...path, name].join('/');
                    if (folder) { path.add(name); } else if (!selected.remove(key)) { selected.add(key); }
                  })),
          ]),
          const SizedBox(height: 10),
          if (weak) Text(t.archiveZipCryptoWarning, textAlign: TextAlign.center,
              style: ts(11.5, color: Palette.sand)),
          Text(t.archiveReadNote, textAlign: TextAlign.center,
              style: ts(11.5, color: Palette.faint)),
        ],
      ]),
    );
  }
}

// ------------------------------------------------------------------ Office and books
