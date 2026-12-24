part of 'live_viewers.dart';

/// A PDF page by page: PDFium renders in the worker, the screen shows the PNG. Search finds pages.
class LivePdfViewer extends StatefulWidget {
  const LivePdfViewer({super.key, required this.file});
  final LiveFile file;

  @override
  State<LivePdfViewer> createState() => _LivePdfViewerState();
}

class _LivePdfViewerState extends State<LivePdfViewer> {
  final _scroll = ScrollController();
  final _hScroll = ScrollController();
  int page = 0, count = 0;
  List<int> order = [];
  final _pageFutures = <int, Future<Uint8List>>{};
  final _pageBytes = <int, Uint8List>{};
  final _protectedPageProviders = <int, MemoryImage>{};
  double _pageAspect = 1 / 1.414;
  double _slotExtent = 600;
  int _width = 0;
  double _zoom = 1.0;
  bool _showZoom = false;
  Timer? _zoomRenderTimer;
  bool editing = false;
  bool saving = false;
  String tool = 'pen';
  final ink = <int, List<(String, List<Offset>)>>{};
  final notes = <int, List<(Offset, String)>>{};
  final undo = <(int, bool)>[]; // (originalPage, isInk)
  final int _lockEpoch = secretsLocked.value;
  bool _locked = false;

  bool get _isProtected => widget.file is! PlaceFile;
  int get visibleCount => order.isEmpty ? count : order.length;
  int get currentOrig => order.isEmpty ? page : order[page.clamp(0, order.length - 1)];
  bool get _drawing => editing && (tool == 'pen' || tool == 'marker');

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_onScroll);
    if (_isProtected) secretsLocked.addListener(_onSecretsLocked);
    unawaited(_reading?.of(widget.file.readingSpot).then((at) { _resumeAt = at?.toInt() ?? 0; _resume(); }));
  }

  final _reading = LiveCore.active?.reading;
  /// The page the last reading stopped at: -1 until known, 0 once shown.
  int _resumeAt = -1;

  void _resume() {
    if (_resumeAt <= 0 || count == 0 || !mounted) return;
    final to = _resumeAt;
    _resumeAt = 0;
    if (page != 0 || to >= count) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _scroll.hasClients) _scroll.jumpTo((to * _slotExtent).clamp(0.0, _scroll.position.maxScrollExtent));
    });
  }

  void _wipeProtectedPages() {
    for (final p in _protectedPageProviders.values) {
      evictProtectedImage(p);
    }
    _protectedPageProviders.clear();
    if (_isProtected) {
      for (final b in _pageBytes.values) {
        b.fillRange(0, b.length, 0);
      }
    }
    _pageBytes.clear();
    _pageFutures.clear();
  }

  void _onSecretsLocked() {
    if (secretsLocked.value == _lockEpoch || _locked) return;
    _locked = true;
    _wipeProtectedPages();
    if (mounted) {
      setState(() {});
      closeAtLock(context);
    }
  }

  ImageProvider _pageProvider(int origIdx, Uint8List bytes) {
    if (!_isProtected) return MemoryImage(bytes);
    final existing = _protectedPageProviders[origIdx];
    if (existing != null && identical(existing.bytes, bytes)) return existing;
    if (existing != null) evictProtectedImage(existing);
    final next = MemoryImage(bytes);
    _protectedPageProviders[origIdx] = next;
    registerProtectedImage(next);
    return next;
  }

  void _onScroll() {
    if (!_scroll.hasClients || _slotExtent <= 1 || visibleCount <= 1) return;
    final next = ((_scroll.offset + _slotExtent * 0.35) / _slotExtent).floor().clamp(0, visibleCount - 1);
    if (next != page) setState(() => page = next);
  }

  void _setZoom(double nextZoom) {
    final clamped = clampDocZoom(nextZoom);
    if ((clamped - _zoom).abs() < 0.001) return;
    final prev = _zoom;
    final prevOffset = _scroll.hasClients ? _scroll.offset : 0.0;
    setState(() => _zoom = clamped);
    if (_scroll.hasClients && prev > 0) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!_scroll.hasClients) return;
        final target = (prevOffset * (clamped / prev)).clamp(0.0, _scroll.position.maxScrollExtent);
        _scroll.jumpTo(target);
      });
    }
    _zoomRenderTimer?.cancel();
    _zoomRenderTimer = Timer(const Duration(milliseconds: 220), () {
      if (!mounted) return;
      _pageFutures.clear();
      setState(() {});
    });
  }

  Future<Uint8List> _pageFuture(int origIdx, int width) {
    if (_width == 0) _width = width;
    if ((width - _width).abs() > 260 && _zoomRenderTimer?.isActive != true) {
      _width = width;
      _pageFutures.clear();
    }
    final epoch = _lockEpoch;
    return _pageFutures[origIdx] ??= widget.file.pdfPage(origIdx, _width).then((r) {
      if (_isProtected && (_locked || secretsLocked.value != epoch || !mounted)) {
        r.$2.fillRange(0, r.$2.length, 0);
        throw StateError('locked');
      }
      if (mounted) {
        final dims = imageSize(r.$2);
        final nextAspect = (dims != null && dims.$2 > 0) ? dims.$1 / dims.$2 : _pageAspect;
        final needsUpdate = r.$1 != count || (nextAspect - _pageAspect).abs() > 0.02;
        _pageBytes[origIdx] = r.$2;
        if (_pageBytes.length > 8) {
          final drop = _pageBytes.keys.firstWhere((k) => (k - currentOrig).abs() > 3, orElse: () => _pageBytes.keys.first);
          final p = _protectedPageProviders.remove(drop);
          if (p != null) evictProtectedImage(p);
          final dropped = _pageBytes.remove(drop);
          if (_isProtected && dropped != null) dropped.fillRange(0, dropped.length, 0);
          _pageFutures.remove(drop);
        }
        if (needsUpdate) {
          setState(() {
            count = r.$1;
            _pageAspect = nextAspect;
            if (order.isEmpty && count > 0) order = List<int>.generate(count, (i) => i);
          });
          _resume();
        }
      }
      return r.$2;
    });
  }

  void _show(int p, int width) {
    final maxIdx = visibleCount > 0 ? visibleCount - 1 : p;
    final target = p.clamp(0, maxIdx < 0 ? 0 : maxIdx);
    page = target;
    if (width > 0) _width = width;
    if (_scroll.hasClients && _slotExtent > 1) {
      final offset = (target * _slotExtent).clamp(0.0, _scroll.position.maxScrollExtent);
      _scroll.animateTo(offset, duration: const Duration(milliseconds: 280), curve: Curves.easeOutCubic);
    }
  }

  @override
  void dispose() {
    // The page number of the file, not of a changed order; the first and the last page start over.
    if (count > 0 && _resumeAt == 0) {
      unawaited(_reading?.remember(widget.file.readingSpot, currentOrig > 0 && currentOrig < count - 1 ? currentOrig : null));
    }
    if (_isProtected) {
      secretsLocked.removeListener(_onSecretsLocked);
      _wipeProtectedPages();
    }
    _zoomRenderTimer?.cancel();
    _scroll.removeListener(_onScroll);
    _scroll.dispose();
    _hScroll.dispose();
    widget.file.pdfClose().catchError((_) {});
    super.dispose();
  }

  void _search() {
    final query = TextEditingController();
    showGlassSheet<void>(context, title: t.viewerDocSearchTitle, avoidKeyboard: true, body: (sheet) => _SearchBody(query: query,
        run: widget.file.pdfSearch,
        onPick: (p) {
          Navigator.of(sheet).pop();
          final idx = order.isEmpty ? p : order.indexOf(p);
          if (idx < 0) {
            notify(t.viewerPdfPageRemoved);
            return;
          }
          setState(() => _show(idx, _width));
        })).whenComplete(query.dispose);
  }

  final marks = <int>{};
  int theme = 0;
  bool reading = false;

  /// Reading theme over the rendered page: light as rendered, sepia, or dark (inverted).
  static const _sepia = ColorFilter.matrix([.39, .77, .19, 0, 0, .35, .69, .17, 0, 0, .27, .53, .13, 0, 0, 0, 0, 0, 1, 0]);
  static const _dark = ColorFilter.matrix([-1, 0, 0, 0, 255, 0, -1, 0, 0, 255, 0, 0, -1, 0, 255, 0, 0, 0, 1, 0]);

  void _toggleEdit() {
    if (widget.file is! PlaceFile) {
      notify(t.viewerExportToEdit);
      return;
    }
    setState(() {
      editing = !editing;
      if (editing) {
        reading = false;
        tool = 'pen';
        if (order.isEmpty && count > 0) order = List<int>.generate(count, (i) => i);
      }
    });
  }

  void _place(int origId, Offset at) {
    if (tool == 'sign') {
      final pts = [
        for (var t = 0.0; t <= 1; t += .02)
          Offset(at.dx + t * .26, at.dy + .02 * math.sin(t * 18) - .03 * t * (1 - t) * 4),
      ];
      setState(() {
        (ink[origId] ??= []).add(('sign', pts));
        undo.add((origId, true));
      });
      return;
    }
    final c = TextEditingController();
    showGlassSheet<void>(context, title: t.viewerPdfPageNote, avoidKeyboard: true, body: (sheet) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Glass2(depth: 1, radius: 14, padding: const EdgeInsets.symmetric(horizontal: 14), child: TextField(
          controller: c,
          autofocus: true,
          style: ts(14.5),
          cursorColor: Palette.accent,
          decoration: InputDecoration(border: InputBorder.none, hintText: t.viewerPdfNoteHint, hintStyle: ts(14, color: Palette.faint)),
        )),
        const SizedBox(height: 10),
        AccentButton(label: t.commonAdd, icon: 'check', onTap: () {
          final text = c.text.trim();
          Navigator.of(sheet).pop();
          if (text.isEmpty) return;
          setState(() {
            (notes[origId] ??= []).add((at, text));
            undo.add((origId, false));
          });
        }),
      ],
    )).whenComplete(c.dispose);
  }

  Future<void> _saveCopy() async {
    if (saving) return;
    final file = widget.file;
    if (file is! PlaceFile) {
      notify(t.viewerExportToSaveCopy);
      return;
    }
    if (!MediaTools.supported) {
      notify(t.viewerPdfExportAndroidOnly);
      return;
    }
    final pagesOrder = order.isNotEmpty ? order : List<int>.generate(count, (i) => i);
    if (pagesOrder.isEmpty) return;
    setState(() => saving = true);
    notify(t.viewerPdfSavingCopy(pagesOrder.length));
    try {
      final exportPages = <PdfExportPage>[];
      for (final origIdx in pagesOrder) {
        final (_, png) = await file.pdfPage(origIdx, 1240);
        final pageStrokes = [
          for (final (t, pts) in ink[origIdx] ?? const <(String, List<Offset>)>[])
            PdfExportStroke(t, [for (final p in pts) ...[p.dx, p.dy]]),
        ];
        final pageNotes = [
          for (final (at, text) in notes[origIdx] ?? const <(Offset, String)>[])
            PdfExportNote(at.dx, at.dy, text),
        ];
        exportPages.add(PdfExportPage(png: png, strokes: pageStrokes, notes: pageNotes));
      }
      final savedName = await MediaTools.exportAnnotatedPdf(file.services, file.placeId, file.path, exportPages);
      Haptics.success();
      notify(t.viewerSavedCopyUntouched(savedName));
      if (mounted) setState(() => editing = false);
    } catch (_) {
      Haptics.error();
      notify(t.viewerPdfSaveCopyFailed);
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  void _pagesSheet() {
    if (count == 0) return;
    if (order.isEmpty) order = List<int>.generate(count, (i) => i);
    showGlassSheet<void>(
      context,
      title: t.viewerPdfPages,
      subtitle: t.viewerPdfPagesSub,
      body: (sheet) => StatefulBuilder(
        builder: (context, set) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          for (var i = 0; i < order.length; i++)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Glass2(
                depth: 1,
                radius: 14,
                padding: const EdgeInsets.fromLTRB(12, 4, 4, 4),
                child: Row(children: [
                  Container(
                    width: 28,
                    height: 36,
                    decoration: BoxDecoration(color: const Color(0xFFF7F5F0), borderRadius: BorderRadius.circular(3)),
                    child: Center(child: Text('${order[i] + 1}', style: const TextStyle(fontSize: 11, color: Color(0xFF26231F)))),
                  ),
                  const SizedBox(width: 12),
                  Expanded(child: Text(t.viewerPageNumber(i + 1), style: ts(13.5, weight: FontWeight.w500))),
                  ToolButton(icon: 'arrowUp', size: 34, onTap: i == 0 ? () {} : () {
                    setState(() {
                      order.insert(i - 1, order.removeAt(i));
                      _show(page.clamp(0, order.length - 1), _width);
                    });
                    set(() {});
                  }),
                  ToolButton(icon: 'arrowDown', size: 34, onTap: i == order.length - 1 ? () {} : () {
                    setState(() {
                      order.insert(i + 1, order.removeAt(i));
                      _show(page.clamp(0, order.length - 1), _width);
                    });
                    set(() {});
                  }),
                  ToolButton(icon: 'trash', size: 34, onTap: order.length <= 1 ? () {} : () {
                    setState(() {
                      order.removeAt(i);
                      _show(page.clamp(0, order.length - 1), _width);
                    });
                    set(() {});
                  }),
                ]),
              ),
            ),
          if (widget.file is PlaceFile) ...[
            const SizedBox(height: 8),
            AccentButton(
              label: saving ? t.commonSaving : t.vaultSaveCopy,
              icon: 'download',
              onTap: () {
                Navigator.of(sheet).pop();
                unawaited(_saveCopy());
              },
            ),
          ],
        ]),
      ),
    );
  }

  Widget _editBar() => Glass2(
        radius: 24,
        liveBlur: true,
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
        child: Row(children: [
          for (final (id, icon, label) in [
            ('hand', 'move', t.viewerToolScroll),
            ('pen', 'edit', t.viewerToolPen),
            ('marker', 'highlighter', t.viewerToolHighlighter),
            ('text', 'text', t.viewerToolText),
            ('sign', 'signature', t.viewerToolSignature),
          ])
            Expanded(child: _PdfEditTool(icon: icon, label: label, active: tool == id, onTap: () => setState(() => tool = id))),
          Expanded(child: _PdfEditTool(icon: 'undo', label: t.commonCancel, onTap: () {
            if (undo.isEmpty) return;
            final (id, isInk) = undo.removeLast();
            setState(() {
              if (isInk) {
                ink[id]?.removeLast();
              } else {
                notes[id]?.removeLast();
              }
            });
          })),
          Expanded(child: _PdfEditTool(icon: 'download', label: saving ? '…' : t.galleryActionCopy, onTap: _saveCopy)),
        ]),
      );

  void _menu() => showGlassSheet<void>(context, title: widget.file.name, subtitle: visibleCount == 0 ? t.viewerDocumentTitle : t.viewerDocumentPages(visibleCount),
      body: (sheet) => StatefulBuilder(builder: (context, set) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(t.viewerReadingTheme, style: ts(13, weight: FontWeight.w600)),
            const SizedBox(height: 8),
            Row(children: [
              for (final (i, label) in [(0, t.viewerThemeLight), (1, t.viewerThemeSepia), (2, t.viewerThemeDark)]) ...[
                if (i > 0) const SizedBox(width: 6),
                Expanded(child: GlassChip(label: label, selected: theme == i, onTap: () { setState(() => theme = i); set(() {}); })),
              ],
            ]),
            const SizedBox(height: 14),
            DocumentZoomMenuSection(
              zoom: _zoom,
              onChanged: (v) {
                _setZoom(v);
                set(() {});
              },
            ),
            const SizedBox(height: 14),
            Text(t.filesBookmarks, style: ts(13, weight: FontWeight.w600)),
            const SizedBox(height: 8),
            if (marks.isEmpty) Text(t.viewerNoBookmarksHint, style: ts(12, color: Palette.faint))
            else GlassList(children: [
              for (final m in marks.toList()..sort())
                GlassRow(icon: 'bookmark', title: t.viewerPageNumber(m + 1), tint: Palette.sand, onTap: () {
                  Navigator.of(sheet).pop();
                  setState(() => _show(m, _width));
                }),
            ]),
            const SizedBox(height: 14),
            GlassList(children: [
              GlassRow(icon: 'expand', title: t.viewerReadingMode, subtitle: t.viewerReadingModeSub, onTap: () {
                Navigator.of(sheet).pop();
                setState(() { reading = true; editing = false; _showZoom = false; });
              }),
              GlassRow(icon: 'copy', title: t.viewerPdfPages, subtitle: t.viewerPagesOrderSub, onTap: () {
                Navigator.of(sheet).pop();
                _pagesSheet();
              }),
              if (Device.current.ocr != null)
                GlassRow(icon: 'scan', title: t.viewerOcrPageAction, subtitle: t.viewerOcrPageSub, tint: Palette.accent, onTap: () {
                  Navigator.of(sheet).pop();
                  unawaited(_ocrCurrentPage());
                }),
              if (widget.file is PlaceFile) ...[
                GlassRow(icon: 'shield', title: t.viewerDocMetaAction, subtitle: t.viewerDocMetaSub, tint: Palette.green, onTap: () {
                  Navigator.of(sheet).pop();
                  final f = widget.file as PlaceFile;
                  unawaited(showDocumentMetadataSheet(context, f.services, f.placeId, f.path, f.name, notify));
                }),
                if (LiveCore.active case final core?)
                  GlassRow(icon: 'share', title: t.fileShare, onTap: () {
                    Navigator.of(sheet).pop();
                    final f = widget.file as PlaceFile;
                    showShareSheet(context, core, notify, [(f.placeId, f.path)]);
                  }),
                GlassRow(icon: 'expand', title: t.fileOpenWith, onTap: () {
                  Navigator.of(sheet).pop();
                  final f = widget.file as PlaceFile;
                  f.services.openWith(f.placeId, f.path).then((ok) => notify(ok ? t.openingElsewhere : t.viewerNoAppShort));
                }),
              ],
            ]),
          ])));

  Future<void> _ocrCurrentPage() async {
    final ocr = Device.current.ocr;
    if (ocr == null) return;
    notify(t.viewerOcrRunning);
    Uint8List? png;
    try {
      final (_, bytes) = await widget.file.pdfPage(currentOrig, 1600);
      png = bytes;
      // A closing screen is still mounted: after a lock nothing more may be read or shown.
      if (!mounted || _locked) return;
      final recognized = (await ocr.recognizeImage(png, languages: 'rus+eng'))?.trim() ?? '';
      if (!mounted || _locked) return;
      final placeFile = widget.file is PlaceFile ? widget.file as PlaceFile : null;
      final canMakeCopy = placeFile != null && count > 0 && count <= 24;
      await showOcrTextSheet(
        context,
        title: '${widget.file.name} · ${t.viewerPageNumber(page + 1)}',
        text: recognized,
        notice: notify,
        protected: _isProtected,
        extraActionLabel: canMakeCopy ? t.viewerOcrSaveSearchable : null,
        extraActionIcon: 'download',
        onExtraAction: canMakeCopy ? () => unawaited(_saveSearchablePdfCopy(placeFile)) : null,
      );
    } catch (_) {
      if (!_locked) notify(t.viewerOcrEmpty);
    } finally {
      if (_isProtected && png != null) {
        png.fillRange(0, png.length, 0);
      }
    }
  }

  Future<void> _saveSearchablePdfCopy(PlaceFile f) async {
    final ocr = Device.current.ocr;
    if (ocr == null || count <= 0) return;
    final total = count.clamp(1, 24);
    const fullCorners = [(0.0, 0.0), (1.0, 0.0), (1.0, 1.0), (0.0, 1.0)];
    try {
      final outPages = <(Uint8List, List<(double, double)>, int, int, String)>[];
      for (var i = 0; i < total; i++) {
        if (!mounted) return;
        notify(t.viewerOcrBuildingPdf(i + 1, total));
        final (_, png) = await widget.file.pdfPage(i, 1600);
        final text = (await ocr.recognizeImage(png, languages: 'rus+eng'))?.trim() ?? '';
        outPages.add((png, fullCorners, 0, 0, text));
      }
      final slash = f.path.lastIndexOf('/');
      final parent = slash >= 0 ? f.path.substring(0, slash) : '';
      final stem = f.name.toLowerCase().endsWith('.pdf') ? f.name.substring(0, f.name.length - 4) : f.name;
      final stamp = DateTime.now().millisecondsSinceEpoch % 10000;
      final outName = '${stem}_ocr_$stamp.pdf';
      await f.services.scanSave(f.placeId, parent, outName, outPages);
      Haptics.success();
      LiveCore.active?.invalidateListings();
      notify(t.viewerOcrSavedPdf(outName));
    } catch (e, st) {
      Haptics.error();
      notifyError(layer: 'ocr', code: 'PDF_OCR_COPY_FAIL', summary: t.scannerSavePdfFailed, error: e, stack: st);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_locked) return const Material(color: Colors.black, child: SizedBox.expand());
    final total = visibleCount;
    return ToolScaffold(
      title: widget.file.name,
      subtitle: total == 0
          ? 'PDF'
          : editing
              ? t.viewerPdfEditPageStatus(page + 1, total)
              : t.viewerPdfPageZoomStatus(page + 1, total, (_zoom * 100).round()),
      scroll: false,
      chrome: !reading,
      actions: [
        ToolButton(icon: 'edit', active: editing, onTap: _toggleEdit),
        ToolButton(icon: 'search', onTap: _search),
        ToolButton(icon: 'bookmark', active: marks.contains(page), onTap: () => setState(() => marks.contains(page) ? marks.remove(page) : marks.add(page))),
        ToolButton(icon: 'more', onTap: _menu),
      ],
      bottom: reading
          ? null
          : Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              if (_showZoom) ...[
                DocumentZoomBar(zoom: _zoom, onChanged: _setZoom),
                const SizedBox(height: 6),
              ],
              if (editing)
                _editBar()
              else
                Glass2(
                  radius: 22,
                  liveBlur: true,
                  padding: const EdgeInsets.fromLTRB(6, 4, 8, 4),
                  child: Row(children: [
                    ToolButton(icon: 'back', onTap: page > 0 ? () => setState(() => _show(page - 1, _width)) : () {}),
                    Expanded(
                      child: total > 1
                          ? GlassSlider(
                              value: page.toDouble().clamp(0, (total - 1).toDouble()),
                              min: 0,
                              max: (total - 1).toDouble(),
                              divisions: total - 1,
                              onChanged: (v) => setState(() => _show(v.round(), _width)),
                            )
                          : const SizedBox(),
                    ),
                    ToolButton(icon: 'next', onTap: page + 1 < total ? () => setState(() => _show(page + 1, _width)) : () {}),
                    const SizedBox(width: 4),
                    Text(total == 0 ? '—' : '${page + 1}/$total', style: ts(11.5, weight: FontWeight.w600)),
                    const SizedBox(width: 6),
                    ZoomPill(zoom: _zoom, active: _showZoom, onTap: () => setState(() => _showZoom = !_showZoom)),
                  ]),
                ),
            ]),
      body: LayoutBuilder(builder: (context, box) {
        final dpr = MediaQuery.devicePixelRatioOf(context);
        final baseW = box.maxWidth.clamp(240.0, 760.0);
        final pageW = (baseW * _zoom).clamp(140.0, 1800.0);
        final pageH = pageW / _pageAspect;
        _slotExtent = pageH + 14;
        final widthPx = (pageW * dpr).round().clamp(360, 2200);
        final itemCount = total > 0 ? total : 1;
        final needsHScroll = pageW > box.maxWidth + 1;
        final contentW = math.max(box.maxWidth, pageW + 16);
        final list = SizedBox(
          width: contentW,
          height: box.maxHeight,
          child: ListView.builder(
            controller: _scroll,
            physics: _drawing ? const NeverScrollableScrollPhysics() : null,
            padding: EdgeInsets.only(bottom: MediaQuery.paddingOf(context).bottom + (_showZoom ? 160 : 104)),
            itemCount: itemCount,
            itemBuilder: (context, idx) {
              final orig = order.isEmpty ? idx : order[idx];
              final cached = _pageBytes[orig];
              final future = _pageFuture(orig, widthPx);
              return Center(
                child: Container(
                  width: pageW,
                  height: pageH,
                  margin: const EdgeInsets.only(bottom: 14),
                  decoration: BoxDecoration(
                      color: const Color(0xFFF7F5F0),
                      borderRadius: BorderRadius.circular(6),
                      boxShadow: const [BoxShadow(color: Color(0x55000000), blurRadius: 20, offset: Offset(0, 8))],
                    ),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(6),
                      child: FutureBuilder<Uint8List>(
                        future: future,
                        initialData: cached,
                        builder: (context, snap) {
                          if (snap.hasError) return Center(child: _failure(_unavailable));
                          final bytes = snap.data;
                          if (bytes == null || _locked) return const Center(child: CircularProgressIndicator());
                          final image = Image(image: _pageProvider(orig, bytes), gaplessPlayback: true, fit: BoxFit.contain);
                          final themed = switch (theme) {
                            1 => ColorFiltered(colorFilter: _sepia, child: image),
                            2 => ColorFiltered(colorFilter: _dark, child: image),
                            _ => image,
                          };
                          return Stack(fit: StackFit.expand, children: [
                            themed,
                            Positioned.fill(child: IgnorePointer(child: CustomPaint(painter: _PdfInkPainter(ink[orig] ?? const [])))),
                            for (final (at, text) in notes[orig] ?? const <(Offset, String)>[])
                              Positioned(
                                left: (at.dx * pageW).clamp(6.0, math.max(6.0, pageW - 80)),
                                top: (at.dy * pageH).clamp(6.0, math.max(6.0, pageH - 32)),
                                child: Container(
                                  constraints: BoxConstraints(maxWidth: pageW * .45),
                                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFFFFE98A),
                                    borderRadius: BorderRadius.circular(6),
                                    boxShadow: const [BoxShadow(color: Color(0x33000000), blurRadius: 6, offset: Offset(0, 2))],
                                  ),
                                  child: Text(text, style: const TextStyle(fontFamily: fontFamily, fontSize: 12, color: Color(0xFF3A3220))),
                                ),
                              ),
                            if (editing && tool != 'hand')
                              Positioned.fill(
                                child: GestureDetector(
                                  behavior: HitTestBehavior.opaque,
                                  onPanStart: _drawing
                                      ? (d) => setState(() {
                                            (ink[orig] ??= []).add((tool, [Offset(d.localPosition.dx / pageW, d.localPosition.dy / pageH)]));
                                            undo.add((orig, true));
                                          })
                                      : null,
                                  onPanUpdate: _drawing
                                      ? (d) => setState(() {
                                            ink[orig]!.last.$2.add(Offset(
                                              (d.localPosition.dx / pageW).clamp(0.0, 1.0),
                                              (d.localPosition.dy / pageH).clamp(0.0, 1.0),
                                            ));
                                          })
                                      : null,
                                  onTapUp: _drawing
                                      ? null
                                      : (d) => _place(orig, Offset((d.localPosition.dx / pageW).clamp(0.0, 1.0), (d.localPosition.dy / pageH).clamp(0.0, 1.0))),
                                ),
                              ),
                          ]);
                        },
                      ),
                    ),
                  ),
                );
              },
            ),
          );
        return GestureDetector(
          onDoubleTap: editing ? null : () => setState(() => reading = !reading),
          child: needsHScroll
              ? SingleChildScrollView(
                  controller: _hScroll,
                  scrollDirection: Axis.horizontal,
                  physics: _drawing ? const NeverScrollableScrollPhysics() : null,
                  child: list,
                )
              : list,
        );
      }),
    );
  }
}

class _PdfEditTool extends StatelessWidget {
  const _PdfEditTool({required this.icon, required this.label, required this.onTap, this.active = false});
  final String icon, label;
  final VoidCallback onTap;
  final bool active;

  @override
  Widget build(BuildContext context) => Pressable(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 6),
          decoration: active ? BoxDecoration(borderRadius: BorderRadius.circular(14), color: Palette.accentWash) : null,
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            RefIcon(icon, size: 18, color: active ? Palette.accent : Palette.text),
            const SizedBox(height: 2),
            Text(label, maxLines: 1, overflow: TextOverflow.ellipsis,
                style: ts(10, weight: active ? FontWeight.w600 : FontWeight.w500, color: active ? Palette.accent : Palette.faint)),
          ]),
        ),
      );
}

class _PdfInkPainter extends CustomPainter {
  const _PdfInkPainter(this.strokes);
  final List<(String, List<Offset>)> strokes;

  @override
  void paint(Canvas canvas, Size size) {
    for (final (tool, pts) in strokes) {
      if (pts.isEmpty) continue;
      final paint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..color = switch (tool) {
          'marker' => const Color(0x66FFD54F),
          'sign' => const Color(0xFF142A5C),
          _ => const Color(0xFF1E4E8C),
        }
        ..strokeWidth = tool == 'marker' ? 14 : 2.2;
      if (pts.length == 1) {
        canvas.drawCircle(Offset(pts.first.dx * size.width, pts.first.dy * size.height), paint.strokeWidth / 2, paint..style = PaintingStyle.fill);
        continue;
      }
      final path = Path()..moveTo(pts.first.dx * size.width, pts.first.dy * size.height);
      for (var i = 1; i < pts.length; i++) {
        path.lineTo(pts[i].dx * size.width, pts[i].dy * size.height);
      }
      canvas.drawPath(path, paint);
    }
  }

  @override
  bool shouldRepaint(covariant _PdfInkPainter old) => true;
}

class _SearchBody extends StatefulWidget {
  const _SearchBody({required this.query, required this.run, required this.onPick});
  final TextEditingController query;
  final Future<List<int>> Function(String) run;
  final ValueChanged<int> onPick;

  @override
  State<_SearchBody> createState() => _SearchBodyState();
}

class _SearchBodyState extends State<_SearchBody> {
  List<int>? found;
  bool busy = false;

  Future<void> _go() async {
    final text = widget.query.text.trim();
    if (text.isEmpty || busy) return;
    setState(() => busy = true);
    try {
      final pages = await widget.run(text);
      if (mounted) setState(() => found = pages);
    } catch (_) {
      if (mounted) setState(() => found = const []);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Glass2(depth: 1, radius: 14, padding: const EdgeInsets.symmetric(horizontal: 14), child: TextField(controller: widget.query,
            autofocus: true, onSubmitted: (_) => _go(), style: ts(14.5), cursorColor: Palette.accent,
            decoration: InputDecoration(border: InputBorder.none, hintText: t.viewerSearchHint))),
        const SizedBox(height: 10),
        if (busy) const Center(child: CircularProgressIndicator())
        else if (found case final pages?)
          pages.isEmpty ? Text(t.commonNothingFound, textAlign: TextAlign.center, style: ts(13, color: Palette.faint))
              : GlassList(children: [for (final p in pages) GlassRow(icon: 'documentCat', title: t.viewerPageNumber(p + 1), onTap: () => widget.onPick(p))])
        else AccentButton(label: t.commonFind, icon: 'search', onTap: _go),
      ]);
}

// ------------------------------------------------------------------ archives
