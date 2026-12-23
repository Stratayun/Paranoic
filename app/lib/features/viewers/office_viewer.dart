part of 'live_viewers.dart';

/// DOCX, EPUB and FB2 as text with headings, lists, tables and pictures; XLSX and ODS as sheets. Read-only,
/// without macros or external content.
class LiveOfficeViewer extends StatefulWidget {
  const LiveOfficeViewer({super.key, required this.file});
  final LiveFile file;

  @override
  State<LiveOfficeViewer> createState() => _LiveOfficeViewerState();
}

class _LiveOfficeViewerState extends State<LiveOfficeViewer> {
  late Future<OfficeDoc> doc = _open();
  /// The document as text, when it was made in the app and can be edited here.
  TextSource? _editable;

  Future<OfficeDoc> _open() => widget.file.officeOpen().then((opened) {
    if (_locked && _isProtected) {
      _zeroOfficeDoc(opened);
    } else {
      _resolvedDoc = opened;
    }
    return opened;
  });

  Future<void> _findEditable() async {
    final file = widget.file, core = LiveCore.active;
    if (file is! PlaceFile || core == null) return;
    final source = await core.openOfficeText(file.placeId, file.path, file.name).catchError((_) => null);
    if (mounted) setState(() => _editable = source);
  }

  Future<void> _edit(TextSource source) async {
    final name = widget.file.name;
    await pushTool<void>(context, name.toLowerCase().endsWith('.xlsx') ? SheetEditor(name: name, source: source, onNotice: notify)
        : TextEditor(name: name, source: source, onNotice: notify, previewInitially: false));
    if (!mounted) return;
    setState(() { doc = _open(); _editable = null; });
    unawaited(_findEditable());
  }

  OfficeDoc? _resolvedDoc;
  final _scroll = ScrollController();
  final _protectedImages = <MemoryImage>{};
  final int _lockEpoch = secretsLocked.value;
  bool _locked = false;
  int sheet = 0;
  int theme = 0; // 0 dark glass, 1 light paper, 2 sepia
  double fontScale = 1.0;
  bool _showZoom = false;
  bool reading = false;
  int _progressPct = 0;

  bool get _isProtected => widget.file is! PlaceFile;

  static const _paperBg = [null, Color(0xFFF7F5F0), Color(0xFFF1E5CC)];
  static const _paperInk = [null, Color(0xFF26231F), Color(0xFF3D2F1C)];

  static void _zeroOfficeDoc(OfficeDoc d) {
    for (final b in d.blocks) {
      final img = b.image;
      if (img != null) img.fillRange(0, img.length, 0);
    }
  }

  @override
  void initState() {
    super.initState();
    if (_isProtected) secretsLocked.addListener(_onSecretsLocked);
    unawaited(_findEditable());
    unawaited(Future.wait<Object?>([doc, ?_reading?.of(widget.file.readingSpot)]).then((r) {
      final at = r.elementAtOrNull(1);
      at is num ? _resume(at.toDouble(), 4) : _placeKnown = true;
    }, onError: (_) {}));
    _scroll.addListener(() {
      if (!_scroll.hasClients) return;
      final max = _scroll.position.maxScrollExtent;
      _fraction = max <= 0 ? 0 : (_scroll.offset / max).clamp(0.0, 1.0);
      final pct = max <= 0 ? 0 : ((_scroll.offset / max) * 100).round().clamp(0, 100);
      if (pct != _progressPct) setState(() => _progressPct = pct);
    });
  }

  final _reading = LiveCore.active?.reading;
  double _fraction = 0;
  /// The kept place was looked up and shown: only then may leaving change it.
  bool _placeKnown = false;

  /// The length of a lazily built text is an estimate that settles as it is laid out: jump, look again, jump.
  void _resume(double fraction, int tries) => WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        if (tries == 0) { _placeKnown = true; return; }
        if (_scroll.hasClients) _scroll.jumpTo(_scroll.position.maxScrollExtent * fraction);
        _resume(fraction, tries - 1);
        setState(() {});
      });

  void _wipeProtectedImages() {
    for (final p in _protectedImages) {
      evictProtectedImage(p);
    }
    _protectedImages.clear();
    final opened = _resolvedDoc;
    _resolvedDoc = null;
    if (_isProtected && opened != null) {
      _zeroOfficeDoc(opened);
    }
  }

  void _onSecretsLocked() {
    if (secretsLocked.value == _lockEpoch || _locked) return;
    _locked = true;
    _wipeProtectedImages();
    if (mounted) {
      setState(() {});
      closeAtLock(context);
    }
  }

  @override
  void dispose() {
    if (_placeKnown) {
      unawaited(_reading?.remember(widget.file.readingSpot, _fraction > .01 && _fraction < .98 ? _fraction : null));
    }
    if (_isProtected) {
      secretsLocked.removeListener(_onSecretsLocked);
      _wipeProtectedImages();
    }
    _scroll.dispose();
    super.dispose();
  }

  void _jumpFraction(double frac) {
    if (!_scroll.hasClients) return;
    final max = _scroll.position.maxScrollExtent;
    _scroll.animateTo((max * frac.clamp(0.0, 1.0)), duration: const Duration(milliseconds: 260), curve: Curves.easeOutCubic);
  }

  void _toc(OfficeDoc d) {
    final chapters = <(int, String)>[];
    for (var i = 0; i < d.blocks.length; i++) {
      final b = d.blocks[i];
      if (b.kind == 1 && b.heading != null) {
        final text = b.runs.map((r) => r.text).join().trim();
        if (text.isNotEmpty) chapters.add((i, text));
      }
    }
    showGlassSheet<void>(
      context,
      title: t.bookTocTitle,
      subtitle: chapters.isEmpty ? t.bookNoHeadings : t.bookSectionsCount(chapters.length),
      body: (sheetCtx) => chapters.isEmpty
          ? Text(t.bookSliderTip, style: ts(13, color: Palette.faint))
          : GlassList(children: [
              for (final (idx, title) in chapters)
                GlassRow(
                  icon: 'bookmark',
                  title: title,
                  subtitle: '${((idx / math.max(1, d.blocks.length - 1)) * 100).round()}%',
                  onTap: () {
                    Navigator.of(sheetCtx).pop();
                    _jumpFraction(idx / math.max(1, d.blocks.length - 1));
                  },
                ),
            ]),
    );
  }

  void _menu(OfficeDoc? d) => showGlassSheet<void>(
        context,
        title: widget.file.name,
        subtitle: t.bookReadingSettings,
        body: (sheetCtx) => StatefulBuilder(builder: (context, set) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(t.viewerReadingTheme, style: ts(13, weight: FontWeight.w600)),
          const SizedBox(height: 8),
          Row(children: [
            for (final (i, label) in [(0, t.viewerThemeDark), (1, t.viewerThemeLight), (2, t.viewerThemeSepia)]) ...[
              if (i > 0) const SizedBox(width: 6),
              Expanded(child: GlassChip(label: label, selected: theme == i, onTap: () { setState(() => theme = i); set(() {}); })),
            ],
          ]),
          const SizedBox(height: 14),
          DocumentZoomMenuSection(
            zoom: fontScale,
            onChanged: (v) {
              setState(() => fontScale = clampDocZoom(v));
              set(() {});
            },
          ),
          const SizedBox(height: 12),
          GlassList(children: [
            GlassRow(icon: 'expand', title: t.viewerReadingMode, subtitle: t.viewerReadingModeSub, onTap: () {
              Navigator.of(sheetCtx).pop();
              setState(() { reading = true; _showZoom = false; });
            }),
            if (d != null && !d.workbook)
              GlassRow(icon: 'bookmark', title: t.bookTocTitle, subtitle: t.bookChapterJump, onTap: () {
                Navigator.of(sheetCtx).pop();
                _toc(d);
              }),
            if (widget.file is PlaceFile && isMetadataDocument(widget.file.name))
              GlassRow(icon: 'shield', title: t.viewerDocMetaAction, subtitle: t.viewerDocMetaSub, tint: Palette.green, onTap: () {
                Navigator.of(sheetCtx).pop();
                final f = widget.file as PlaceFile;
                unawaited(showDocumentMetadataSheet(context, f.services, f.placeId, f.path, f.name, notify));
              }),
            if (widget.file case final PlaceFile f)
              if (LiveCore.active case final core?)
                GlassRow(icon: 'share', title: t.fileShare, onTap: () {
                  Navigator.of(sheetCtx).pop();
                  showShareSheet(context, core, notify, [(f.placeId, f.path)]);
                }),
            if (widget.file is PlaceFile)
              GlassRow(icon: 'expand', title: t.fileOpenWith, onTap: () {
                Navigator.of(sheetCtx).pop();
                final f = widget.file as PlaceFile;
                f.services.openWith(f.placeId, f.path).then((ok) => notify(ok ? t.openingElsewhere : t.viewerNoAppShort));
              }),
          ]),
        ])),
      );

  Widget _block(DocBlock b, Color? inkColor) {
    switch (b.kind) {
      case 2:
        return _table(b.rows, inkColor);
      case 3:
        final image = b.image;
        if (image == null || _locked) return const SizedBox();
        final provider = MemoryImage(image);
        if (_isProtected) {
          _protectedImages.add(provider);
          registerProtectedImage(provider);
        }
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: ClipRRect(borderRadius: BorderRadius.circular(10), child: Image(image: provider, gaplessPlayback: true)),
        );
      default:
        final baseSize = switch (b.heading) { 0 => 24.0, 1 => 20.0, 2 => 17.5, null => 14.5, _ => 15.5 };
        final size = baseSize * fontScale;
        final weight = b.heading == null ? FontWeight.w400 : FontWeight.w700;
        final spans = [
          for (final r in b.runs)
            TextSpan(
              text: r.text,
              style: ts(size, weight: r.bold ? FontWeight.w700 : weight, height: size * 1.48, color: inkColor).copyWith(
                fontStyle: r.italic ? FontStyle.italic : null,
                decoration: r.underline ? TextDecoration.underline : null,
              ),
            ),
        ];
        return Padding(
          padding: EdgeInsets.only(top: b.heading == null ? 4 : 14, bottom: 4),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            if (b.list) Padding(padding: const EdgeInsets.only(right: 8), child: Text('•', style: ts(size, color: inkColor))),
            Expanded(child: Text.rich(TextSpan(children: spans))),
          ]),
        );
    }
  }

  Widget _table(List<List<String>> rows, Color? inkColor) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Table(
            defaultColumnWidth: const IntrinsicColumnWidth(),
            border: TableBorder.all(color: (inkColor ?? Palette.text).withValues(alpha: .18)),
            children: [
              for (final row in rows)
                TableRow(children: [
                  for (var i = 0; i < (rows.map((r) => r.length).fold(0, (a, b) => a > b ? a : b)); i++)
                    Padding(
                      padding: EdgeInsets.symmetric(horizontal: (8 * fontScale).clamp(4.0, 16.0), vertical: (5 * fontScale).clamp(3.0, 10.0)),
                      child: Text(i < row.length ? row[i] : '', style: ts(13 * fontScale, color: inkColor)),
                    ),
                ]),
            ],
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    if (_locked) return const Material(color: Colors.black, child: SizedBox.expand());
    return FutureBuilder<OfficeDoc>(
        future: doc,
        builder: (context, snap) {
          final d = snap.data;
          final bg = _paperBg[theme];
          final inkColor = _paperInk[theme];
          final zoomPct = (fontScale * 100).round();
          return ToolScaffold(
            title: widget.file.name,
            subtitle: d == null
                ? t.viewerDocumentTitle
                : d.workbook
                    ? t.viewerSpreadsheetZoom(zoomPct)
                    : t.viewerDocumentProgressZoom(_progressPct, zoomPct),
            maxWidth: 820,
            scroll: false,
            chrome: !reading,
            actions: [
              if (_editable case final source?) ToolButton(icon: 'edit', onTap: () => _edit(source)),
              if (d != null && d.workbook) ToolButton(icon: 'zoom', active: _showZoom, onTap: () => setState(() => _showZoom = !_showZoom)),
              if (d != null && !d.workbook) ToolButton(icon: 'bookmark', onTap: () => _toc(d)),
              ToolButton(icon: 'more', onTap: () => _menu(d)),
            ],
            bottom: reading || d == null
                ? null
                : d.workbook
                    ? (_showZoom ? DocumentZoomBar(zoom: fontScale, onChanged: (v) => setState(() => fontScale = v)) : null)
                    : Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                        if (_showZoom) ...[
                          DocumentZoomBar(zoom: fontScale, onChanged: (v) => setState(() => fontScale = v)),
                          const SizedBox(height: 6),
                        ],
                        Glass2(
                          radius: 22,
                          liveBlur: true,
                          padding: const EdgeInsets.fromLTRB(6, 4, 8, 4),
                          child: Row(children: [
                            ToolButton(icon: 'back', onTap: () => _jumpFraction((_progressPct - 10) / 100.0)),
                            Expanded(
                              child: GlassSlider(
                                value: _progressPct.toDouble(),
                                min: 0,
                                max: 100,
                                onChanged: (v) => _jumpFraction(v / 100.0),
                              ),
                            ),
                            ToolButton(icon: 'next', onTap: () => _jumpFraction((_progressPct + 10) / 100.0)),
                            const SizedBox(width: 4),
                            Text('$_progressPct%', style: ts(11.5, weight: FontWeight.w600)),
                            const SizedBox(width: 6),
                            ZoomPill(zoom: fontScale, active: _showZoom, onTap: () => setState(() => _showZoom = !_showZoom)),
                          ]),
                        ),
                      ]),
            body: snap.hasError
                ? _failure(_unavailable)
                : d == null
                    ? const Center(child: CircularProgressIndicator())
                    : d.workbook
                        ? Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                            SizedBox(
                              height: 36,
                              child: ListView(scrollDirection: Axis.horizontal, children: [
                                for (var i = 0; i < d.sheets.length; i++)
                                  Padding(
                                    padding: const EdgeInsets.only(right: 6),
                                    child: GlassChip(label: d.sheets[i].name, selected: i == sheet, onTap: () => setState(() => sheet = i)),
                                  ),
                              ]),
                            ),
                            const SizedBox(height: 8),
                            Expanded(
                              child: SingleChildScrollView(
                                padding: EdgeInsets.only(bottom: MediaQuery.paddingOf(context).bottom + (_showZoom ? 100 : 24)),
                                child: d.sheets.isNotEmpty ? _table(d.sheets[sheet.clamp(0, d.sheets.length - 1)].rows, inkColor) : const SizedBox(),
                              ),
                            ),
                          ])
                        : GestureDetector(
                            onDoubleTap: () => setState(() => reading = !reading),
                            child: Container(
                              decoration: BoxDecoration(
                                color: bg ?? Palette.text.withValues(alpha: .04),
                                borderRadius: BorderRadius.circular(20),
                                border: bg == null ? Border.all(color: Palette.text.withValues(alpha: .08)) : null,
                              ),
                              child: ListView.builder(
                                controller: _scroll,
                                padding: EdgeInsets.fromLTRB(18, 16, 18, MediaQuery.paddingOf(context).bottom + (_showZoom ? 160 : 104)),
                                itemCount: d.blocks.length + (d.truncated ? 1 : 0),
                                itemBuilder: (context, index) {
                                  if (index == d.blocks.length) {
                                    return Padding(
                                      padding: const EdgeInsets.only(top: 12),
                                      child: Text(
                                        t.viewerDocumentTruncated,
                                        textAlign: TextAlign.center,
                                        style: ts(11.5, color: inkColor?.withValues(alpha: .6) ?? Palette.faint),
                                      ),
                                    );
                                  }
                                  return RepaintBoundary(child: _block(d.blocks[index], inkColor));
                                },
                              ),
                            ),
                          ),
          );
        },
      );
  }
}

// ------------------------------------------------------------------ video and audio
