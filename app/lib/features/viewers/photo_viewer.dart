part of 'live_viewers.dart';

/// Photos of a folder, swiped one by one; each is decoded to the screen's size in the worker (or hardware decoder for local files).
class LivePhotoViewer extends StatefulWidget {
  const LivePhotoViewer({super.key, required this.files, required this.start, this.preview, this.previewProvider});
  final List<LiveFile> files;
  final int start;
  /// The tapped tile's picture bytes (for non-local files).
  final Uint8List? preview;
  /// Already-decoded grid tile ImageProvider for instant 0 ms Hero & frame-0 display.
  final ImageProvider? previewProvider;

  @override
  State<LivePhotoViewer> createState() => _LivePhotoViewerState();
}

/// Snappy photo flight between a Media tile and the viewer.
Route<void> livePhotoRoute(Widget viewer) => PageRouteBuilder<void>(opaque: false,
    transitionDuration: const Duration(milliseconds: 340), reverseTransitionDuration: const Duration(milliseconds: 260),
    pageBuilder: (_, _, _) => viewer,
    transitionsBuilder: (_, a, _, child) => FadeTransition(
        opacity: CurvedAnimation(parent: a, curve: const Interval(0, .55, curve: Curves.easeOut), reverseCurve: Curves.easeIn), child: child));

/// Width / height of a picture from its header (PNG, WebP, JPEG, GIF, BMP).
double? _pngAspect(Uint8List png) {
  final size = imageSize(png);
  return size == null || size.$2 == 0 ? null : size.$1 / size.$2;
}

class _LivePhotoViewerState extends State<LivePhotoViewer> {
  // Match the upper bound of the isolated image worker, in physical pixels.
  static const _maxSide = 2048;
  late final List<LiveFile> _files = List.of(widget.files);
  late final pages = PageController(initialPage: widget.start.clamp(0, math.max(0, widget.files.length - 1)));
  late int index = widget.start.clamp(0, math.max(0, widget.files.length - 1));
  /// Decoded pictures near the current one only: a long swipe through an album keeps memory flat.
  final _cache = <int, Future<Uint8List>>{};
  final _done = <int, Uint8List>{};
  final _thumbsDone = <int, Uint8List>{};
  final _protectedProviders = <int, MemoryImage>{};
  final _protectedThumbProviders = <int, MemoryImage>{};
  final _heads = <int, Future<(int, Uint8List)?>>{};
  final _precached = <int>{};
  final int _lockEpoch = secretsLocked.value;
  bool _locked = false;

  bool get _isProtected => _files.any((f) => f is! PlaceFile);

  @override
  void initState() {
    super.initState();
    if (_isProtected) secretsLocked.addListener(_onSecretsLocked);
  }

  void _removeCurrentPhoto() {
    if (!mounted || _files.isEmpty) return;
    _files.removeAt(index);
    _cache.clear();
    _done.clear();
    _heads.clear();
    _thumbs.clear();
    _precached.clear();
    if (_files.isEmpty) {
      Navigator.of(context).pop();
      return;
    }
    final next = index.clamp(0, _files.length - 1);
    setState(() {
      index = next;
      turns = 0;
      zoom.value = Matrix4.identity();
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && pages.hasClients) pages.jumpToPage(index);
    });
  }

  void _wipeProtectedBuffers() {
    for (final provider in _protectedProviders.values) {
      evictProtectedImage(provider);
    }
    _protectedProviders.clear();
    for (final provider in _protectedThumbProviders.values) {
      evictProtectedImage(provider);
    }
    _protectedThumbProviders.clear();
    if (_isProtected) {
      for (final bytes in _done.values) {
        bytes.fillRange(0, bytes.length, 0);
      }
      for (final bytes in _thumbsDone.values) {
        bytes.fillRange(0, bytes.length, 0);
      }
    }
    _done.clear();
    _thumbsDone.clear();
    _cache.clear();
    _thumbs.clear();
    _heads.clear();
  }

  void _onSecretsLocked() {
    if (secretsLocked.value == _lockEpoch || _locked) return;
    _locked = true;
    _wipeProtectedBuffers();
    if (mounted) {
      setState(() {});
      closeAtLock(context);
    }
  }

  String? _localPathFor(LiveFile file) =>
      file is PlaceFile ? LiveCore.active?.localPathSync(file.placeId, file.path) : null;

  Uint8List? _previewFor(int i) =>
      _done[i] ?? (i == widget.start && _files.length == widget.files.length ? widget.preview : null) ?? LiveCore.active?.peekThumbByFileId(_files[i].id);

  void _precacheNeighbor(int i, int side) {
    if (i < 0 || i >= _files.length || !_precached.add(i)) return;
    final path = _localPathFor(_files[i]);
    if (path == null) return;
    final provider = localFileImageProvider(path, maxSide: side);
    if (provider == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(precacheImage(provider, context, onError: (_, _) {}));
    });
  }

  Future<Uint8List> _load(int i, int side) {
    final epoch = _lockEpoch;
    return _cache[i] ??= _files[i].imagePng(side).then((png) {
      if (_isProtected && (_locked || secretsLocked.value != epoch || !mounted)) {
        png.fillRange(0, png.length, 0);
        throw StateError('locked');
      }
      if ((i - index).abs() <= 2) {
        _done[i] = png;
      } else if (_isProtected) {
        png.fillRange(0, png.length, 0);
      }
      return png;
    });
  }

  ImageProvider _memoryProvider(int i, Uint8List bytes) {
    if (!_isProtected) return MemoryImage(bytes);
    final existing = _protectedProviders[i];
    if (existing != null && identical(existing.bytes, bytes)) return existing;
    if (existing != null) evictProtectedImage(existing);
    final next = MemoryImage(bytes);
    _protectedProviders[i] = next;
    registerProtectedImage(next);
    return next;
  }

  void _trim() {
    _cache.removeWhere((k, _) => (k - index).abs() > 2);
    final dropDone = [for (final k in _done.keys) if ((k - index).abs() > 2) k];
    for (final k in dropDone) {
      final p = _protectedProviders.remove(k);
      if (p != null) evictProtectedImage(p);
      final b = _done.remove(k);
      if (_isProtected && b != null) b.fillRange(0, b.length, 0);
    }
    _heads.removeWhere((k, _) => (k - index).abs() > 8);
    _precached.removeWhere((k) => (k - index).abs() > 2);
  }

  /// «1 из 4 · 5,6 МБ · 3840×2160»; the size and dimensions come once the header is read.
  Widget _line(int i) => FutureBuilder<(int, Uint8List)?>(
      future: _heads[i] ??= _files[i].head(256 * 1024).catchError((_) => null),
      builder: (context, snap) {
        final parts = [t.commonOfTotal(i + 1, _files.length)];
        if (snap.data case (final bytes, final head)) {
          parts.add(_size(bytes));
          if (imageSize(head) case (final w, final h)) parts.add('$w×$h');
        }
        return Text(parts.join(' · '), maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(11.5, color: Palette.faint));
      });

  Widget _photoError(int i, Object? error) => Center(child: Column(mainAxisSize: MainAxisSize.min, children: [
    // The core's error by name: screens do not depend on the bridge types.
    _failure(switch ('$error'.split('.').last) {
      'denied' => t.viewerNoFileAccess,
      'limit' => t.viewerPhotoTooLarge,
      'invalid' || 'damaged' => t.viewerPhotoCorrupt,
      'busy' || 'unavailable' => t.viewerPhotoUnavailable,
      _ => t.viewerPhotoOpenFailed,
    }),
    GhostButton(label: t.commonRetry, icon: 'refresh', onTap: () => setState(() => _cache.remove(i))),
  ]));

  Animation<double>? _routeAnim;
  bool _landed = false;

  void _onRouteStatus(AnimationStatus status) {
    final done = status == AnimationStatus.completed;
    if (mounted && _landed != done) setState(() => _landed = done);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final anim = ModalRoute.of(context)?.animation;
    if (!identical(_routeAnim, anim)) {
      _routeAnim?.removeStatusListener(_onRouteStatus);
      _routeAnim = anim;
      _landed = anim == null || anim.isCompleted;
      anim?.addStatusListener(_onRouteStatus);
    }
  }

  @override
  void dispose() {
    if (_isProtected) {
      secretsLocked.removeListener(_onSecretsLocked);
      _wipeProtectedBuffers();
    }
    _routeAnim?.removeStatusListener(_onRouteStatus);
    pages.dispose();
    zoom.dispose();
    super.dispose();
  }

  int turns = 0;
  bool strip = false, immersive = false;
  final zoom = TransformationController();

  void _go(int i) {
    if (i < 0 || i >= _files.length) return;
    pages.animateToPage(i, duration: const Duration(milliseconds: 260), curve: Curves.easeOutCubic);
  }

  Widget _wrapZoomable(int i, Widget child) => GestureDetector(
        onTap: () => setState(() => immersive = !immersive),
        onDoubleTap: () => setState(() => zoom.value = zoom.value.getMaxScaleOnAxis() > 1.1
            ? Matrix4.identity()
            : (Matrix4.identity()..scaleByDouble(2, 2, 1, 1))),
        child: InteractiveViewer(
          transformationController: i == index ? zoom : null,
          maxScale: 6,
          child: Center(
            child: RotatedBox(
              quarterTurns: i == index ? turns : 0,
              child: Hero(tag: 'live-photo:${_files[i].id}', flightShuttleBuilder: photoFlightShuttle, child: child),
            ),
          ),
        ),
      );

  Widget _page(int i, int side) {
    if (_locked || i >= _files.length) return const SizedBox.shrink();
    final file = _files[i];
    final localPath = _localPathFor(file);
    final localProvider = localPath == null ? null : localFileImageProvider(localPath, maxSide: side);
    if (localProvider != null) {
      // Fast hardware decode directly from shared storage (~15-25 ms, zero PNG re-encode, native HEIC/AVIF/JPEG).
      _precacheNeighbor(i + 1, side);
      _precacheNeighbor(i - 1, side);
      final preview = _previewFor(i);
      final gridThumb = (i == widget.start && _files.length == widget.files.length ? widget.previewProvider : null) ?? localFileImageProvider(localPath!, maxSide: 320);
      return _wrapZoomable(
        i,
        Image(
          image: localProvider,
          fit: BoxFit.contain,
          gaplessPlayback: true,
          filterQuality: FilterQuality.medium,
          frameBuilder: (context, child, frame, wasSynchronouslyLoaded) {
            if (wasSynchronouslyLoaded || frame != null) return child;
            if (preview != null) {
              return Image.memory(preview, fit: BoxFit.contain, gaplessPlayback: true, filterQuality: FilterQuality.medium);
            }
            if (gridThumb != null) {
              return Image(
                image: gridThumb,
                fit: BoxFit.contain,
                gaplessPlayback: true,
                filterQuality: FilterQuality.medium,
                frameBuilder: (c, thumbChild, thumbFrame, sync) => (sync || thumbFrame != null)
                    ? thumbChild
                    : const SizedBox(width: 36, height: 36, child: CircularProgressIndicator()),
                errorBuilder: (_, _, _) => const SizedBox(width: 36, height: 36, child: CircularProgressIndicator()),
              );
            }
            return const SizedBox(width: 36, height: 36, child: CircularProgressIndicator());
          },
          errorBuilder: (context, error, _) => _photoError(i, error),
        ),
      );
    }

    // Vaults, Personal Safe and remote places: decode strictly in the isolated worker (no plaintext on disk).
    final future = _load(i, side);
    if (!_isProtected && i + 1 < _files.length) _load(i + 1, side);
    return FutureBuilder<Uint8List>(future: future, builder: (context, snap) {
      if (_locked) return const SizedBox.shrink();
      if (snap.hasError) return _photoError(i, snap.error);
      final bytes = snap.data ?? _previewFor(i);
      if (bytes == null) return const Center(child: CircularProgressIndicator());
      final aspect = _pngAspect(bytes) ?? 1;
      final provider = _memoryProvider(i, bytes);
      return _wrapZoomable(
        i,
        AspectRatio(
          aspectRatio: aspect,
          child: Image(image: provider, fit: BoxFit.cover, gaplessPlayback: true, filterQuality: FilterQuality.medium),
        ),
      );
    });
  }

  void _editPhotoMetadata(PlaceFile file, Map<String, String> existing) {
    showGlassSheet<void>(
      context,
      title: t.viewerCustomMetaTitle,
      subtitle: t.viewerCustomMetaSub,
      avoidKeyboard: true,
      body: (sheet) => CustomMetadataForm(
        initialAuthor: existing['author'] ?? '',
        initialDescription: existing['description'] ?? '',
        initialDate: existing['date'] ?? '',
        initialPlace: existing['place'] ?? '',
        onSave: (a, d, dt, place) async {
          try {
            final saved = await MediaTools.writePhotoMetadata(
              file.services,
              file.placeId,
              file.path,
              author: a,
              description: d,
              dateTime: dt,
              place: place,
            );
            if (sheet.mounted) Navigator.of(sheet).pop();
            Haptics.success();
            unawaited(LiveCore.active?.refreshMedia());
            notify(t.commonSavedItem(saved));
          } catch (_) {
            Haptics.error();
            notify(t.viewerWriteMetaFailed);
          }
        },
      ),
    );
  }

  void _info(LiveFile file) {
    final futureMeta = file is PlaceFile && MediaTools.supported
        ? MediaTools.readPhotoMetadata(file.services, file.placeId, file.path)
        : Future.value(const <String, String>{});
    showGlassSheet<void>(
      context,
      title: file.name,
      subtitle: t.viewerInfoAndMeta,
      body: (sheet) => FutureBuilder<Map<String, String>>(
        future: futureMeta,
        builder: (context, snap) {
          final meta = snap.data ?? const <String, String>{};
          return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            GlassList(children: [
              GlassRow(icon: 'images', title: t.commonFile, subtitle: file.name, trailing: const SizedBox()),
              GlassRow(icon: 'drive', title: t.filesPropWhere, subtitle: file is PlaceFile ? (file.parent.isEmpty ? t.viewerInPlaceRoot : file.parent) : t.viewerInVault,
                  trailing: const SizedBox()),
              if (meta['camera'] case final cam?) GlassRow(icon: 'scan', title: t.viewerMetaCamera, subtitle: cam, trailing: const SizedBox()),
              if (meta['date'] case final dt?) GlassRow(icon: 'clock', title: t.viewerMetaTaken, subtitle: dt, trailing: const SizedBox()),
              if (meta['author'] case final au?) GlassRow(icon: 'edit', title: t.viewerMetaAuthor, subtitle: au, trailing: const SizedBox()),
              if (meta['description'] case final ds?) GlassRow(icon: 'documentCat', title: t.viewerMetaDescription, subtitle: ds, trailing: const SizedBox()),
              if (meta['place'] case final pl?)
                GlassRow(icon: 'globe', title: t.viewerMetaPlace, subtitle: pl, tint: Palette.sand, trailing: const SizedBox())
              else if (meta['gps'] != null)
                GlassRow(icon: 'globe', title: t.viewerMetaGps, subtitle: t.viewerMetaPresent, tint: Palette.sand, trailing: const SizedBox()),
              GlassRow(icon: 'shield', title: t.viewerIsolation, subtitle: t.viewerPhotoIsolated, trailing: SizedBox()),
            ]),
            if (file is PlaceFile && MediaTools.supported) ...[
              const SizedBox(height: 10),
              GhostButton(label: t.viewerStripMeta, icon: 'shield', onTap: () async {
                Navigator.of(sheet).pop();
                notify(t.viewerCreatingCleanCopy);
                try {
                  final saved = await MediaTools.stripPhotoMetadata(file.services, file.placeId, file.path);
                  Haptics.success();
                  unawaited(LiveCore.active?.refreshMedia());
                  notify(t.viewerCleanCopySaved(saved));
                } catch (_) {
                  Haptics.error();
                  notify(t.viewerStripMetaFailed);
                }
              }),
              const SizedBox(height: 8),
              GhostButton(label: t.viewerCustomTags, icon: 'edit', onTap: () {
                Navigator.of(sheet).pop();
                _editPhotoMetadata(file, meta);
              }),
            ],
          ]);
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_locked || _files.isEmpty) return const Material(color: Colors.black, child: SizedBox.expand());
    final size = MediaQuery.sizeOf(context);
    final side = ((size.longestSide * MediaQuery.devicePixelRatioOf(context)).round()).clamp(512, _maxSide);
    final file = _files[index];
    final pad = MediaQuery.paddingOf(context);
    final showChrome = _landed && !immersive;
    return Material(color: Colors.black, child: BackdropGroup(child: Stack(fit: StackFit.expand, children: [
      PageView.builder(controller: pages, itemCount: _files.length,
          onPageChanged: (i) => setState(() { index = i; turns = 0; zoom.value = Matrix4.identity(); _trim(); }),
          itemBuilder: (context, i) => _page(i, side)),
      // Keep chrome hidden until the Hero leaves the Navigator Overlay, then fade frosted bars in on top of the photo.
      AnimatedOpacity(
        opacity: showChrome ? 1 : 0,
        duration: Duration(milliseconds: _landed ? 180 : 0),
        curve: Curves.easeOut,
        child: IgnorePointer(
          ignoring: !showChrome,
          child: Stack(children: [
            Positioned(left: 10, right: 10, top: pad.top + 10, child: Center(child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 980),
              child: Glass2(radius: 22, liveBlur: true, padding: const EdgeInsets.all(6), child: Row(children: [
                ToolButton(icon: 'back', onTap: () => Navigator.of(context).pop()),
                const SizedBox(width: 6),
                Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(file.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(15, weight: FontWeight.w600)),
                  _line(index),
                ])),
                ToolButton(icon: 'info', onTap: () => _info(file)),
                if (file is PlaceFile) ToolButton(icon: 'more', onTap: () => placeFileActions(context, file, onDeleted: _removeCurrentPhoto)),
              ]))))),
            Positioned(left: 10, right: 10, bottom: pad.bottom + 12, child: Center(child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 760),
              child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                if (Prefs.get<bool>('media.details'))
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Glass2(
                      radius: 16,
                      liveBlur: true,
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                      child: Row(children: [
                        RefIcon('info', size: 14, color: Palette.faint),
                        const SizedBox(width: 8),
                        Expanded(child: _line(index)),
                        if (file is PlaceFile && file.parent.isNotEmpty) ...[
                          const SizedBox(width: 8),
                          Text(file.parent.split('/').last, maxLines: 1, overflow: TextOverflow.ellipsis,
                              style: ts(11.5, color: Palette.faint)),
                        ],
                      ]),
                    ),
                  ),
                if (strip) Padding(padding: const EdgeInsets.only(bottom: 8), child: Glass2(radius: 20, liveBlur: true, padding: const EdgeInsets.all(6), child: SizedBox(height: 56,
                  child: ListView.separated(scrollDirection: Axis.horizontal, itemCount: _files.length,
                    separatorBuilder: (_, _) => const SizedBox(width: 6),
                    itemBuilder: (context, i) {
                      final f = _files[i];
                      final localPath = _localPathFor(f);
                      final localProv = localPath == null ? null : localFileImageProvider(localPath, maxSide: 160);
                      return GestureDetector(
                        onTap: () => _go(i),
                        child: Container(
                          width: 60,
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: i == index ? Palette.accent : Colors.transparent, width: 2),
                          ),
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(10),
                            child: localProv != null
                                ? Image(image: localProv, fit: BoxFit.cover, gaplessPlayback: true, filterQuality: FilterQuality.low,
                                    errorBuilder: (_, _, _) => ColoredBox(color: Palette.text.withValues(alpha: .08)))
                                : FutureBuilder<Uint8List>(
                                    future: _thumbs[i] ??= f.imagePng(200).then((b) {
                                      if (_locked) {
                                        b.fillRange(0, b.length, 0);
                                        return Uint8List(0);
                                      }
                                      if (_isProtected && b.isNotEmpty) _thumbsDone[i] = b;
                                      return b;
                                    }).catchError((_) => Uint8List(0)),
                                    builder: (context, snap) {
                                      final data = snap.data;
                                      if (_locked || data == null || data.isEmpty) {
                                        return ColoredBox(color: Palette.text.withValues(alpha: .08));
                                      }
                                      final prov = _isProtected
                                          ? _protectedThumbProviders.putIfAbsent(i, () {
                                              final p = MemoryImage(data);
                                              registerProtectedImage(p);
                                              return p;
                                            })
                                          : MemoryImage(data);
                                      return Image(image: prov, fit: BoxFit.cover);
                                    },
                                  ),
                          ),
                        ),
                      );
                    })))),
                ActionBar(items: [
                  ('back', t.commonBack, () => _go(index - 1)),
                  ('zoom', t.viewerZoom, () => setState(() => zoom.value = zoom.value.getMaxScaleOnAxis() > 1.1 ? Matrix4.identity()
                      : (Matrix4.identity()..scaleByDouble(2, 2, 1, 1)))),
                  ('rotate', t.viewerRotate, () => setState(() => turns = (turns + 1) % 4)),
                  ('images', t.viewerFilmstrip, () => setState(() => strip = !strip)),
                  ('edit', t.commonEdit, () {
                    if (file is! PlaceFile) {
                      notify(t.viewerExportToEdit);
                      return;
                    }
                    pushTool(context, LivePhotoEditor(file: file, preview: _done[index] ?? (index == widget.start && _files.length == widget.files.length ? widget.preview : null)));
                  }),
                  ('next', t.commonNext, () => _go(index + 1)),
                  ('expand', t.viewerFitScreen, () => setState(() => immersive = true)),
                ]),
              ])))),
          ]),
        ),
      ),
      if (_landed && immersive)
        Positioned(top: pad.top + 10, left: 10, child: Glass2(radius: 16, liveBlur: true, padding: const EdgeInsets.all(4),
            child: ToolButton(icon: 'back', onTap: () => setState(() => immersive = false)))),
    ])));
  }

  final _thumbs = <int, Future<Uint8List>>{};
}
