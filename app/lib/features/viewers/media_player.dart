part of 'live_viewers.dart';

/// 0:42, 12:05, 1:02:33.
String playLength(Duration d) {
  final s = (d.inSeconds % 60).toString().padLeft(2, '0');
  return d.inHours > 0 ? '${d.inHours}:${(d.inMinutes % 60).toString().padLeft(2, '0')}:$s' : '${d.inMinutes}:$s';
}

const videoExtensions = {'mp4', 'mkv', 'webm', 'mov', 'avi', '3gp', 'm4v'};
const audioExtensions = {'mp3', 'flac', 'ogg', 'opus', 'm4a', 'wav', 'aac'};

/// Plays a video or audio file: a plain file on this device by its path, anything else read through the core
/// (a loopback address, range by range; no copy on disk).
class LiveMediaPlayer extends StatefulWidget {
  const LiveMediaPlayer({super.key, required this.name, required this.open, required this.video, this.bytes, this.protected = false, this.spot});
  final String name;
  final Future<MediaSource> Function() open;
  final bool video;
  final int? bytes;
  final bool protected;
  /// Where to keep the place it stopped at; null keeps nothing (encrypted files).
  final ReadingSpot? spot;

  @override
  State<LiveMediaPlayer> createState() => _LiveMediaPlayerState();
}

/// Continues where it stopped, once the length is known. Short ones ([least]) always start over.
Future<void> _resumePlaying(Player player, ReadingSpot? spot, Duration least) async {
  final at = await LiveCore.active?.reading.of(spot);
  if (at == null) return;
  final length = player.state.duration > Duration.zero
      ? player.state.duration
      : await player.stream.duration.firstWhere((d) => d > Duration.zero, orElse: () => Duration.zero);
  final to = Duration(milliseconds: at.toInt());
  if (length < least || to >= length) return;
  await player.seek(to);
  final s = to.inSeconds;
  notify(t.mediaResumedAt('${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}'));
}

void _keepPlace(ReadingSpot? spot, Duration at, Duration length, Duration least) {
  if (length <= Duration.zero) return;
  const edge = Duration(seconds: 15);
  final inside = length >= least && at > edge && length - at > edge;
  unawaited(LiveCore.active?.reading.remember(spot, inside ? at.inMilliseconds : null));
}

const _leastVideo = Duration(minutes: 3), _leastAudio = Duration(minutes: 15);

bool _mediaKitReady = false;
void _ensureMediaKit() {
  if (_mediaKitReady) return;
  MediaKit.ensureInitialized();
  _mediaKitReady = true;
}

class _LiveMediaPlayerState extends State<LiveMediaPlayer> {
  late final Player player;
  late final VideoController controller;
  final int _lockEpoch = secretsLocked.value;
  /// The kept place was looked up and shown: only then may leaving change it.
  bool _placeKnown = false;
  final _subs = <StreamSubscription<Object?>>[];
  MediaSource? source;
  String? error;
  bool _locked = false;

  bool _chrome = true;
  bool _playing = true;
  bool _trimming = false;
  bool _exporting = false;
  RangeValues _trimRange = const RangeValues(0, 1);
  late bool _muted = widget.video && Prefs.get<bool>('media.muted');
  Duration _position = Duration.zero;
  Duration _duration = Duration.zero;
  int? _width;
  int? _height;
  double? _dragMs;

  bool get _isProtected => widget.protected || (source?.protected ?? false);

  @override
  void initState() {
    super.initState();
    secretsLocked.addListener(_onSecretsLocked);
    _ensureMediaKit();
    player = Player();
    controller = VideoController(player);
    _subs.add(player.stream.playing.listen((v) => mediaPlaying(this, v)));
    _subs.add(player.stream.playing.listen((v) { if (mounted && !_locked && _playing != v) setState(() => _playing = v); }));
    _subs.add(player.stream.position.listen((v) {
      if (!mounted || _locked || _dragMs != null) return;
      if ((v.inMilliseconds - _position.inMilliseconds).abs() >= 200 || v == Duration.zero) {
        setState(() => _position = v);
      }
    }));
    _subs.add(player.stream.duration.listen((v) { if (mounted && !_locked && _duration != v) setState(() => _duration = v); }));
    _subs.add(player.stream.width.listen((v) { if (mounted && !_locked && _width != v) setState(() => _width = v); }));
    _subs.add(player.stream.height.listen((v) { if (mounted && !_locked && _height != v) setState(() => _height = v); }));
    _subs.add(player.stream.volume.listen((v) {
      final m = v == 0;
      if (mounted && !_locked && _muted != m) setState(() => _muted = m);
    }));
    _subs.add(player.stream.completed.listen((done) {
      if (mounted && !_locked && done) setState(() { _playing = false; _chrome = true; });
    }));
    _start();
  }

  void _onSecretsLocked() {
    if (!_isProtected || secretsLocked.value == _lockEpoch || _locked) return;
    _locked = true;
    unawaited(player.stop().catchError((_) {}));
    final current = source;
    source = null;
    if (current != null) unawaited(current.close().catchError((_) {}));
    if (mounted) closeAtLock(context);
  }

  Future<void> _start() async {
    try {
      final opened = await widget.open();
      final isProt = widget.protected || opened.protected;
      if (!mounted || _locked || (isProt && secretsLocked.value != _lockEpoch)) {
        await opened.close();
        if (mounted && isProt && !_locked) _onSecretsLocked();
        return;
      }
      source = opened;
      if (_muted) await player.setVolume(0);
      await player.open(Media(opened.uri.toString()));
      unawaited(_resumePlaying(player, isProt ? null : widget.spot, _leastVideo).then((_) => _placeKnown = true, onError: (_) {}));
      // mpv also reports recoverable problems here (a hardware decoder it then replaces): only a file that never
      // starts is reported as unplayable.
      _subs.add(player.stream.error.listen((_) async {
        await Future<void>.delayed(const Duration(seconds: 3));
        if (mounted && !_locked && player.state.duration == Duration.zero) setState(() => error = t.mediaPlaybackUnsupported);
      }));
    } catch (_) {
      if (mounted && !_locked) setState(() => error = _unavailable);
    }
  }

  @override
  void dispose() {
    secretsLocked.removeListener(_onSecretsLocked);
    for (final s in _subs) { unawaited(s.cancel()); }
    mediaPlaying(this, false);
    if (_placeKnown && !_isProtected) _keepPlace(widget.spot, _position, _duration, _leastVideo);
    player.dispose();
    source?.close();
    super.dispose();
  }

  String _time(Duration d) {
    final total = d.inSeconds.clamp(0, 359999);
    final h = total ~/ 3600;
    final m = (total % 3600) ~/ 60;
    final s = (total % 60).toString().padLeft(2, '0');
    return h > 0 ? '$h:${m.toString().padLeft(2, '0')}:$s' : '$m:$s';
  }

  String _resolutionLabel(int? w, int? h) {
    if (w == null || h == null || w == 0 || h == 0) return '';
    final maxSide = w > h ? w : h;
    if (maxSide >= 3800) return '4K';
    if (maxSide >= 2500) return '2K';
    if (maxSide >= 1900) return '1080p';
    if (maxSide >= 1200) return '720p';
    return '$w×$h';
  }

  String _videoSubtitle() {
    final parts = <String>[
      if (widget.bytes != null && widget.bytes! > 0) _size(widget.bytes!),
      if (_resolutionLabel(_width, _height) case final res when res.isNotEmpty) res,
      if (_muted) t.mediaMutedBadge,
    ];
    return parts.isEmpty ? t.categoryVideo : parts.join(' · ');
  }

  Future<void> _togglePlay() async {
    if (!_playing && _duration > Duration.zero && _position >= _duration - const Duration(milliseconds: 250)) {
      await player.seek(Duration.zero);
    }
    await player.playOrPause();
  }

  Future<void> _toggleMute() async {
    final next = !_muted;
    await player.setVolume(next ? 0 : 100);
    if (mounted) setState(() => _muted = next);
  }

  void _toggleTrim() {
    final localPath = source?.uri.scheme == 'file' ? source!.uri.toFilePath() : null;
    if (localPath == null) {
      notify(t.videoTrimExportFirst);
      return;
    }
    if (!MediaTools.supported) {
      notify(t.videoTrimAndroidOnly);
      return;
    }
    final totalMs = _duration.inMilliseconds.toDouble();
    if (totalMs <= 1000) {
      notify(t.videoTrimWaitDuration);
      return;
    }
    setState(() {
      _trimming = !_trimming;
      if (_trimming) {
        final double start = _position.inMilliseconds.toDouble().clamp(0.0, math.max(0.0, totalMs - 1000.0)).toDouble();
        final double end = math.min(totalMs, start + math.min(10000.0, totalMs - start));
        _trimRange = RangeValues(start, math.max(start + 500.0, end).clamp(0.0, totalMs).toDouble());
      }
    });
  }

  Future<void> _exportTrim() async {
    if (_exporting) return;
    final localPath = source?.uri.scheme == 'file' ? source!.uri.toFilePath() : null;
    if (localPath == null || !MediaTools.supported) return;
    final startMs = _trimRange.start.round();
    final endMs = _trimRange.end.round();
    if (endMs - startMs < 400) {
      notify(t.videoTrimTooShort);
      return;
    }
    setState(() => _exporting = true);
    notify(t.videoTrimSaving);
    try {
      final saved = await MediaTools.trimOrCleanVideo(localPath, startMs: startMs, endMs: endMs, suffix: t.videoTrimSuffix);
      Haptics.success();
      unawaited(LiveCore.active?.refreshMedia());
      notify(t.videoTrimSaved(saved));
      if (mounted) setState(() => _trimming = false);
    } catch (_) {
      Haptics.error();
      notify(t.videoTrimSaveFailed);
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  Future<void> _stripMetadata() async {
    final localPath = source?.uri.scheme == 'file' ? source!.uri.toFilePath() : null;
    if (localPath == null || !MediaTools.supported) return;
    notify(t.videoCleanCreating);
    try {
      final saved = await MediaTools.trimOrCleanVideo(localPath, startMs: 0, endMs: -1, suffix: 'clean');
      Haptics.success();
      unawaited(LiveCore.active?.refreshMedia());
      notify(t.viewerCleanCopySaved(saved));
    } catch (_) {
      Haptics.error();
      notify(t.viewerStripMetaFailed);
    }
  }

  void _showInfo() {
    final localVideo = widget.video && source?.uri.scheme == 'file' && MediaTools.supported;
    showGlassSheet<void>(
      context,
      title: widget.name,
      subtitle: t.commonInfo,
      body: (sheet) => GlassList(children: [
        if (widget.video && _width != null && _height != null && _width! > 0 && _height! > 0)
          GlassRow(icon: 'videoCat', title: t.videoPropFrame, subtitle: '$_width × $_height', trailing: const SizedBox()),
        GlassRow(icon: 'clock', title: t.mediaPropDuration, subtitle: _time(_duration), trailing: const SizedBox()),
        if (widget.bytes != null && widget.bytes! > 0)
          GlassRow(icon: 'storageclean', title: t.filesPropSize, subtitle: _size(widget.bytes!), trailing: const SizedBox()),
        GlassRow(icon: 'shield', title: t.mediaPropReading, trailing: const SizedBox(),
            subtitle: source?.uri.scheme == 'file' ? t.mediaReadDirect : t.mediaReadThroughCore),
        if (localVideo)
          GlassRow(
            icon: 'shield',
            title: t.viewerCleanCopyTitle,
            subtitle: t.videoCleanSub,
            onTap: () {
              Navigator.of(sheet).pop();
              unawaited(_stripMetadata());
            },
          ),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (widget.video) return _buildVideo(context);
    final total = _duration.inMilliseconds <= 0 ? 1.0 : _duration.inMilliseconds.toDouble();
    final posMs = (_dragMs ?? _position.inMilliseconds.toDouble()).clamp(0.0, total);
    return ToolScaffold(
      title: widget.name,
      subtitle: t.categoryAudio,
      scroll: false,
      actions: [
        ToolButton(icon: 'info', onTap: _showInfo),
        ToolButton(icon: _muted ? 'mute' : 'volume', onTap: _toggleMute),
      ],
      body: error != null
          ? _failure(error!)
          : Center(child: Glass2(radius: 28, padding: const EdgeInsets.all(22), child: Column(
              mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Center(child: IconDisc('audioCat', color: Palette.accent, size: 72)),
                const SizedBox(height: 14),
                Text(widget.name, textAlign: TextAlign.center, maxLines: 2, style: ts(15, weight: FontWeight.w600)),
                const SizedBox(height: 10),
                GlassSlider(
                  value: posMs,
                  max: total,
                  onChangeStart: (v) => setState(() => _dragMs = v),
                  onChanged: (v) => setState(() => _dragMs = v),
                  onChangeEnd: (v) {
                    setState(() { _position = Duration(milliseconds: v.round()); _dragMs = null; });
                    unawaited(player.seek(Duration(milliseconds: v.round())));
                  },
                ),
                Row(children: [
                  Text(_time(Duration(milliseconds: posMs.round())), style: ts(11.5, color: Palette.faint)),
                  const Spacer(),
                  Text(_time(_duration), style: ts(11.5, color: Palette.faint)),
                ]),
                const SizedBox(height: 6),
                Center(child: ToolButton(icon: _playing ? 'pause' : 'play', onTap: _togglePlay)),
              ]))),
    );
  }

  Widget _buildVideo(BuildContext context) {
    final pad = MediaQuery.paddingOf(context);
    final totalMs = _duration.inMilliseconds <= 0 ? 1.0 : _duration.inMilliseconds.toDouble();
    final currentMs = (_dragMs ?? _position.inMilliseconds.toDouble()).clamp(0.0, totalMs);
    final trimStart = _trimRange.start.clamp(0.0, totalMs);
    final trimEnd = _trimRange.end.clamp(trimStart, totalMs);
    return Material(
      color: Colors.black,
      child: BackdropGroup(
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => setState(() => _chrome = !_chrome),
          child: Stack(fit: StackFit.expand, children: [
            Positioned.fill(
              child: error != null
                  ? Center(child: Padding(padding: const EdgeInsets.all(24), child: _failure(error!)))
                  : Video(controller: controller, controls: NoVideoControls, fill: Colors.black, fit: BoxFit.contain),
            ),
            AnimatedOpacity(
              opacity: _chrome ? 1 : 0,
              duration: const Duration(milliseconds: 200),
              child: IgnorePointer(
                ignoring: !_chrome,
                child: Stack(children: [
                  Positioned(
                    left: 10,
                    right: 10,
                    top: pad.top + 10,
                    child: Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 980),
                        child: Glass2(
                          radius: 22,
                          liveBlur: true,
                          padding: const EdgeInsets.all(6),
                          child: Row(children: [
                            ToolButton(icon: 'back', onTap: () => Navigator.of(context).maybePop()),
                            const SizedBox(width: 6),
                            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                              Text(widget.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(15.5, weight: FontWeight.w600)),
                              Text(_videoSubtitle(), maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(11.5, color: Palette.faint)),
                            ])),
                            ToolButton(icon: 'info', onTap: _showInfo),
                          ]),
                        ),
                      ),
                    ),
                  ),
                  if (error == null)
                    Center(
                      child: Pressable(
                        onTap: _togglePlay,
                        child: SizedBox(
                          width: 76,
                          height: 76,
                          child: Glass2(
                            radius: 38,
                            liveBlur: true,
                            child: Center(child: RefIcon(_playing ? 'pause' : 'play', size: 28, color: Palette.text)),
                          ),
                        ),
                      ),
                    ),
                  if (_trimming)
                    Positioned(
                      left: 10,
                      right: 10,
                      bottom: pad.bottom + 78,
                      child: Center(
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 980),
                          child: Glass2(
                            radius: 22,
                            liveBlur: true,
                            padding: const EdgeInsets.fromLTRB(14, 10, 10, 8),
                            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                              Row(children: [
                                Expanded(
                                  child: Text(
                                    t.videoTrimRange(_time(Duration(milliseconds: trimStart.round())), _time(Duration(milliseconds: trimEnd.round())), _time(Duration(milliseconds: (trimEnd - trimStart).round()))),
                                    style: ts(12.5, weight: FontWeight.w600),
                                  ),
                                ),
                                Pressable(
                                  onTap: _exportTrim,
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                                    decoration: BoxDecoration(borderRadius: BorderRadius.circular(12), gradient: Palette.accentFill),
                                    child: Text(_exporting ? t.commonSaving : t.commonExport, style: ts(12.5, weight: FontWeight.w600, color: Palette.ink)),
                                  ),
                                ),
                              ]),
                              SliderTheme(
                                data: SliderThemeData(
                                  trackHeight: 5,
                                  activeTrackColor: Palette.accent,
                                  inactiveTrackColor: Palette.text.withValues(alpha: .15),
                                  thumbColor: Palette.accent,
                                  overlayColor: Palette.accent.withValues(alpha: .15),
                                ),
                                child: RangeSlider(
                                  values: RangeValues(trimStart, trimEnd),
                                  max: totalMs,
                                  onChanged: (v) {
                                    setState(() => _trimRange = v);
                                    unawaited(player.seek(Duration(milliseconds: v.start.round())));
                                  },
                                ),
                              ),
                            ]),
                          ),
                        ),
                      ),
                    ),
                  Positioned(
                    left: 10,
                    right: 10,
                    bottom: pad.bottom + 12,
                    child: Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 980),
                        child: Glass2(
                          radius: 22,
                          liveBlur: true,
                          padding: const EdgeInsets.fromLTRB(14, 6, 6, 6),
                          child: Row(children: [
                            Text(_time(Duration(milliseconds: currentMs.round())), style: ts(12, weight: FontWeight.w600)),
                            Expanded(
                              child: GlassSlider(
                                value: currentMs,
                                max: totalMs,
                                onChangeStart: (v) => setState(() => _dragMs = v),
                                onChanged: (v) => setState(() => _dragMs = v),
                                onChangeEnd: (v) {
                                  setState(() { _position = Duration(milliseconds: v.round()); _dragMs = null; });
                                  unawaited(player.seek(Duration(milliseconds: v.round())));
                                },
                              ),
                            ),
                            Text(_time(_duration), style: ts(12, color: Palette.faint)),
                            const SizedBox(width: 4),
                            ToolButton(icon: _muted ? 'mute' : 'volume', onTap: _toggleMute),
                            ToolButton(icon: 'cut', active: _trimming, onTap: _toggleTrim),
                          ]),
                        ),
                      ),
                    ),
                  ),
                ]),
              ),
            ),
          ]),
        ),
      ),
    );
  }
}

/// Compact frosted bottom audio player: scrubbable 48-bar waveform, play/pause, ±10 s, mute.
Future<void> openLiveAudio(
  BuildContext context, {
  required String name,
  required Future<MediaSource> Function() open,
  int? bytes,
  bool protected = false,
  ReadingSpot? spot,
}) {
  final ext = name.contains('.') ? name.substring(name.lastIndexOf('.') + 1).toUpperCase() : t.audioPlayerBadge;
  final subtitle = bytes != null && bytes > 0 ? '$ext · ${_size(bytes)}' : ext;
  return showGlassSheet<void>(
    context,
    title: name,
    subtitle: subtitle,
    body: (_) => _LiveAudioSheet(name: name, open: open, protected: protected, spot: spot),
  );
}

class _LiveAudioSheet extends StatefulWidget {
  const _LiveAudioSheet({required this.name, required this.open, this.protected = false, this.spot});
  final ReadingSpot? spot;
  final String name;
  final Future<MediaSource> Function() open;
  final bool protected;

  @override
  State<_LiveAudioSheet> createState() => _LiveAudioSheetState();
}

class _LiveAudioSheetState extends State<_LiveAudioSheet> {
  static const _bars = 48;
  late final Player _player;
  final int _lockEpoch = secretsLocked.value;
  /// The kept place was looked up and shown: only then may leaving change it.
  bool _placeKnown = false;
  final _subs = <StreamSubscription<Object?>>[];
  MediaSource? _source;
  String? _error;
  bool _locked = false;
  bool _playing = true;
  bool _completed = false;
  bool _muted = false;
  Duration _position = Duration.zero;
  Duration _duration = Duration.zero;
  double? _scrubFrac;
  late final int _seed = widget.name.codeUnits.fold(17, (h, c) => (h * 31 + c) & 0x7FFFFFFF);

  bool get _isProtected => widget.protected || (_source?.protected ?? false);

  @override
  void initState() {
    super.initState();
    secretsLocked.addListener(_onSecretsLocked);
    _ensureMediaKit();
    _player = Player();
    _subs.add(_player.stream.playing.listen((v) => mediaPlaying(this, v && _isProtected)));
    _subs.add(_player.stream.playing.listen((v) {
      if (!mounted || _locked) return;
      if (_playing != v) setState(() { _playing = v; if (v) _completed = false; });
    }));
    _subs.add(_player.stream.position.listen((v) {
      if (!mounted || _locked || _scrubFrac != null) return;
      final nearEnd = _duration > Duration.zero && v >= _duration - const Duration(milliseconds: 120);
      if (_completed && !_playing) return;
      if ((v.inMilliseconds - _position.inMilliseconds).abs() >= 50 || v == Duration.zero || nearEnd) {
        setState(() => _position = v);
      }
    }));
    _subs.add(_player.stream.duration.listen((v) {
      if (!mounted || _locked || _duration == v) return;
      setState(() {
        _duration = v;
        if (_completed && v > Duration.zero) _position = v;
      });
    }));
    _subs.add(_player.stream.volume.listen((v) {
      final m = v == 0;
      if (mounted && !_locked && _muted != m) setState(() => _muted = m);
    }));
    _subs.add(_player.stream.completed.listen((done) {
      if (!mounted || _locked || !done) return;
      setState(() {
        _completed = true;
        _playing = false;
        if (_duration > Duration.zero) _position = _duration;
      });
    }));
    _start();
  }

  void _onSecretsLocked() {
    if (!_isProtected || secretsLocked.value == _lockEpoch || _locked) return;
    _locked = true;
    unawaited(_player.stop().catchError((_) {}));
    final current = _source;
    _source = null;
    if (current != null) unawaited(current.close().catchError((_) {}));
    if (mounted) closeAtLock(context);
  }

  Future<void> _start() async {
    try {
      final opened = await widget.open();
      final isProt = widget.protected || opened.protected;
      if (!mounted || _locked || (isProt && secretsLocked.value != _lockEpoch)) {
        await opened.close();
        if (mounted && isProt && !_locked) _onSecretsLocked();
        return;
      }
      _source = opened;
      await _player.open(Media(opened.uri.toString()));
      unawaited(_resumePlaying(_player, isProt ? null : widget.spot, _leastAudio).then((_) => _placeKnown = true, onError: (_) {}));
      _subs.add(_player.stream.error.listen((_) async {
        await Future<void>.delayed(const Duration(seconds: 3));
        if (mounted && !_locked && _player.state.duration == Duration.zero) setState(() => _error = t.mediaPlaybackUnsupported);
      }));
    } catch (_) {
      if (mounted && !_locked) setState(() => _error = _unavailable);
    }
  }

  @override
  void dispose() {
    secretsLocked.removeListener(_onSecretsLocked);
    for (final s in _subs) { unawaited(s.cancel()); }
    mediaPlaying(this, false);
    if (_placeKnown && !_isProtected) _keepPlace(widget.spot, _position, _duration, _leastAudio);
    _player.dispose();
    _source?.close();
    super.dispose();
  }

  Future<void> _seekBy(int deltaSec) async {
    final totalMs = _duration.inMilliseconds;
    if (totalMs <= 0) return;
    final next = (_position.inMilliseconds + deltaSec * 1000).clamp(0, totalMs);
    setState(() {
      _completed = next >= totalMs;
      _position = Duration(milliseconds: next);
    });
    await _player.seek(Duration(milliseconds: next));
  }

  Future<void> _togglePlay() async {
    if (!_playing && (_completed || (_duration > Duration.zero && _position >= _duration - const Duration(milliseconds: 250)))) {
      setState(() {
        _completed = false;
        _position = Duration.zero;
        _playing = true;
      });
      await _player.seek(Duration.zero);
      await _player.play();
      return;
    }
    await _player.playOrPause();
  }

  Future<void> _toggleMute() async {
    final next = !_muted;
    await _player.setVolume(next ? 0 : 100);
    if (mounted) setState(() => _muted = next);
  }

  void _seekToFrac(double frac) {
    final clamped = frac.clamp(0.0, 1.0);
    final ms = (_duration.inMilliseconds * clamped).round();
    setState(() {
      _completed = clamped >= 0.999;
      _position = Duration(milliseconds: ms);
      _scrubFrac = null;
    });
    if (_duration.inMilliseconds > 0) unawaited(_player.seek(Duration(milliseconds: ms)));
  }

  @override
  Widget build(BuildContext context) {
    if (_error != null) return _failure(_error!);
    final totalMs = _duration.inMilliseconds;
    final frac = _scrubFrac ?? (_completed ? 1.0 : (totalMs > 0 ? (_position.inMilliseconds / totalMs).clamp(0.0, 1.0) : 0.0));
    final shownPos = _completed && _scrubFrac == null ? _duration : Duration(milliseconds: (totalMs * frac).round());
    return Column(children: [
      LayoutBuilder(builder: (context, box) {
        final w = math.max(1.0, box.maxWidth);
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: (d) => _seekToFrac(d.localPosition.dx / w),
          onHorizontalDragUpdate: (d) => setState(() => _scrubFrac = (d.localPosition.dx / w).clamp(0.0, 1.0)),
          onHorizontalDragEnd: (_) { if (_scrubFrac != null) _seekToFrac(_scrubFrac!); },
          child: SizedBox(
            height: 64,
            width: w,
            child: CustomPaint(
              painter: _WaveformPainter(
                bars: _bars,
                seed: _seed,
                fraction: frac,
                active: Palette.accent,
                inactive: Palette.text.withValues(alpha: .25),
              ),
            ),
          ),
        );
      }),
      const SizedBox(height: 12),
      Row(children: [
        Text(playLength(shownPos), style: ts(12, weight: FontWeight.w600)),
        const Spacer(),
        ToolButton(icon: 'rotate', onTap: () => unawaited(_seekBy(-10))),
        const SizedBox(width: 8),
        Pressable(
          onTap: _togglePlay,
          child: Container(
            width: 56,
            height: 56,
            decoration: BoxDecoration(shape: BoxShape.circle, gradient: Palette.accentFill),
            child: Center(child: RefIcon(_playing ? 'pause' : 'play', size: 24, color: Palette.ink)),
          ),
        ),
        const SizedBox(width: 8),
        ToolButton(icon: 'refresh', onTap: () => unawaited(_seekBy(10))),
        const Spacer(),
        ToolButton(icon: _muted ? 'mute' : 'volume', size: 34, onTap: _toggleMute),
        const SizedBox(width: 4),
        Text(playLength(_duration), style: ts(12, color: Palette.faint)),
      ]),
    ]);
  }
}

class _WaveformPainter extends CustomPainter {
  const _WaveformPainter({required this.bars, required this.seed, required this.fraction, required this.active, required this.inactive});
  final int bars;
  final int seed;
  final double fraction;
  final Color active;
  final Color inactive;

  @override
  void paint(Canvas canvas, Size size) {
    final activeBars = fraction >= 0.995 ? bars : (fraction * bars).round();
    final step = size.width / bars;
    final pActive = Paint()..color = active;
    final pInactive = Paint()..color = inactive;
    final midY = size.height / 2;
    for (var i = 0; i < bars; i++) {
      final h = 10 + 44 * (.5 + .5 * math.sin((i + seed % 11) * .68) * math.cos((i + seed % 7) * .25)).abs();
      final cx = (i + 0.5) * step;
      final rect = RRect.fromRectAndRadius(
        Rect.fromCenter(center: Offset(cx, midY), width: 3, height: h),
        const Radius.circular(2),
      );
      canvas.drawRRect(rect, i < activeBars ? pActive : pInactive);
    }
  }

  @override
  bool shouldRepaint(covariant _WaveformPainter old) =>
      old.fraction != fraction || old.active != active || old.inactive != inactive || old.seed != seed;
}
